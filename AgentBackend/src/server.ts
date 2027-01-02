import { timingSafeEqual } from "node:crypto";
import {
  createServer,
  type IncomingMessage,
  type Server,
  type ServerResponse
} from "node:http";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";

import { InMemoryConversationStore } from "./conversationStore.js";
import {
  AgentProviderGateway,
  type ProviderGatewayLike,
  type ProviderGatewayTurnRequest
} from "./providerGateway.js";
import {
  isAgentProviderId,
  PROVIDER_DEFINITIONS,
  validateModelId,
  validateProviderAPIKey
} from "./providerCatalog.js";
import { AgentProviderError } from "./providerError.js";
import { validateDateString } from "./toolPolicy.js";
import {
  silentLogger,
  type AgentImageInput,
  type AgentImageMediaType,
  type AgentProviderId,
  type FetchLike,
  type Logger
} from "./types.js";

const MAX_BODY_BYTES = 8_000_000;
const MAX_IMAGES = 3;
const MAX_IMAGE_BYTES = 2_000_000;
const MAX_TOTAL_IMAGE_BYTES = 5_000_000;
const ALLOWED_IMAGE_TYPES = new Set<AgentImageMediaType>([
  "image/jpeg",
  "image/png",
  "image/webp"
]);
const ALLOWED_REQUEST_KEYS = new Set([
  "previousResponseId",
  "currentDate",
  "provider",
  "model",
  "baseURL",
  "message",
  "images",
  "toolResults"
]);

export interface AgentServerOptions {
  proxyToken: string;
  apiKey?: string;
  model?: string;
  providerAPIKeys?: Partial<Record<AgentProviderId, string>>;
  host?: string;
  port?: number;
  upstreamBaseURL?: string;
  providerBaseURLs?: Partial<Record<AgentProviderId, string>>;
  fetchImpl?: FetchLike;
  logger?: Logger;
  maxBodyBytes?: number;
  upstreamTimeoutMs?: number;
  allowUnsafeProviderURLs?: boolean;
  conversationStore?: InMemoryConversationStore;
}

interface ParsedTurnRequest {
  previousResponseId?: string;
  currentDate: string;
  provider: AgentProviderId;
  model: string;
  baseURL?: string;
  message?: string;
  images?: AgentImageInput[];
  toolResults?: Array<{ callId: string; output: string }>;
}

class HttpError extends Error {
  readonly status: number;

  constructor(status: number, message: string) {
    super(message);
    this.name = "HttpError";
    this.status = status;
  }
}

export function createAgentServer(
  options: AgentServerOptions,
  providerGateway?: ProviderGatewayLike
): Server {
  if (!options.proxyToken.trim()) {
    throw new Error("missing_agent_proxy_token");
  }

  const logger = options.logger ?? silentLogger;
  const maxBodyBytes = options.maxBodyBytes ?? MAX_BODY_BYTES;
  const fallbackKeys: Partial<Record<AgentProviderId, string>> = {
    ...(options.providerAPIKeys ?? {})
  };
  if (options.apiKey?.trim() && !fallbackKeys.openai) {
    fallbackKeys.openai = options.apiKey.trim();
  }
  const baseURLOverrides: Partial<Record<AgentProviderId, string>> = {
    ...(options.providerBaseURLs ?? {})
  };
  if (options.upstreamBaseURL?.trim()) {
    baseURLOverrides.openai = options.upstreamBaseURL.trim();
  }

  let gateway: ProviderGatewayLike;
  if (providerGateway) {
    gateway = providerGateway;
  } else {
    gateway = new AgentProviderGateway({
      ...(options.fetchImpl ? { fetchImpl: options.fetchImpl } : {}),
      ...(options.upstreamTimeoutMs !== undefined
        ? { timeoutMs: options.upstreamTimeoutMs }
        : {}),
      ...(options.allowUnsafeProviderURLs
        ? { allowUnsafeProviderURLs: true }
        : {}),
      ...(Object.keys(baseURLOverrides).length > 0
        ? { baseURLOverrides }
        : {}),
      ...(options.conversationStore
        ? { conversationStore: options.conversationStore }
        : {})
    });
  }
  const defaultProvider: AgentProviderId = "openai";
  const defaultModel =
    options.model?.trim() || PROVIDER_DEFINITIONS[defaultProvider].defaultModel;

  return createServer((request, response) => {
    void handleRequest(
      request,
      response,
      options.proxyToken,
      maxBodyBytes,
      gateway,
      fallbackKeys,
      defaultProvider,
      defaultModel,
      logger
    ).catch(() => {
      logger.error("unhandled_proxy_error");
      sendJson(response, 500, { error: "Agent 代理发生内部错误" });
    });
  });
}

async function handleRequest(
  request: IncomingMessage,
  response: ServerResponse,
  expectedToken: string,
  maxBodyBytes: number,
  gateway: ProviderGatewayLike,
  fallbackKeys: Partial<Record<AgentProviderId, string>>,
  defaultProvider: AgentProviderId,
  defaultModel: string,
  logger: Logger
): Promise<void> {
  const method = request.method ?? "GET";
  const path = new URL(request.url ?? "/", "http://localhost").pathname;

  if (method === "GET" && path === "/healthz") {
    sendJson(response, 200, { status: "ok" });
    return;
  }

  if (path !== "/v1/agent/turn") {
    sendJson(response, 404, { error: "接口不存在" });
    return;
  }
  if (method !== "POST") {
    response.setHeader("Allow", "POST");
    sendJson(response, 405, { error: "请求方法不支持" });
    return;
  }
  if (!isAuthorized(request.headers.authorization, expectedToken)) {
    sendJson(response, 401, { error: "未授权" });
    return;
  }

  try {
    const contentType = request.headers["content-type"] ?? "";
    if (!contentType.toLowerCase().startsWith("application/json")) {
      throw new HttpError(415, "Content-Type 必须为 application/json");
    }
    const contentLength = Number(request.headers["content-length"] ?? "0");
    if (Number.isFinite(contentLength) && contentLength > maxBodyBytes) {
      throw new HttpError(413, "请求体过大");
    }
    const rawBody = await readBody(request, maxBodyBytes);
    let parsedJSON: unknown;
    try {
      parsedJSON = JSON.parse(rawBody);
    } catch {
      throw new HttpError(400, "请求体不是有效 JSON");
    }
    const turn = parseTurnRequest(parsedJSON, defaultProvider, defaultModel);
    const apiKey = resolveAPIKey(request, turn.provider, fallbackKeys);
    const result = await gateway.createTurn({
      ...turn,
      apiKey
    });
    sendJson(response, 200, result);
  } catch (error) {
    if (error instanceof HttpError) {
      sendJson(response, error.status, { error: error.message });
      return;
    }
    if (error instanceof AgentProviderError) {
      logger.error("agent_provider_error", {
        code: error.code,
        ...(error.status ? { status: error.status } : {})
      });
      sendJson(response, statusForProviderError(error), {
        error: messageForProviderError(error)
      });
      return;
    }
    throw error;
  }
}

function parseTurnRequest(
  value: unknown,
  defaultProvider: AgentProviderId,
  defaultModel: string
): ParsedTurnRequest {
  if (!isRecord(value)) {
    throw new HttpError(400, "请求体必须是 JSON 对象");
  }
  if (Object.keys(value).some((key) => !ALLOWED_REQUEST_KEYS.has(key))) {
    throw new HttpError(400, "请求包含不允许的字段");
  }
  if (!validateDateString(value.currentDate)) {
    throw new HttpError(400, "currentDate 必须是有效的 YYYY-MM-DD 日期");
  }

  const provider =
    value.provider === undefined
      ? defaultProvider
      : isAgentProviderId(value.provider)
        ? value.provider
        : null;
  if (!provider) {
    throw new HttpError(400, "不支持的模型服务商");
  }

  const model =
    value.model === undefined
      ? provider === "openai"
        ? defaultModel
        : PROVIDER_DEFINITIONS[provider].defaultModel
      : value.model;
  if (!validateModelId(model)) {
    throw new HttpError(400, "model 格式无效");
  }

  let baseURL: string | undefined;
  if (value.baseURL !== undefined && value.baseURL !== null) {
    if (
      typeof value.baseURL !== "string" ||
      !value.baseURL.trim() ||
      value.baseURL.length > 1_000
    ) {
      throw new HttpError(400, "baseURL 无效");
    }
    baseURL = value.baseURL.trim();
  }
  if (provider === "openai_compatible" && !baseURL) {
    throw new HttpError(400, "OpenAI 兼容接口必须提供 baseURL");
  }
  if (provider !== "openai_compatible" && baseURL) {
    throw new HttpError(400, "只有 OpenAI 兼容接口可以设置 baseURL");
  }

  let previousResponseId: string | undefined;
  if (value.previousResponseId !== undefined && value.previousResponseId !== null) {
    if (
      typeof value.previousResponseId !== "string" ||
      !/^(resp|conv)_[A-Za-z0-9_-]{1,200}$/.test(value.previousResponseId)
    ) {
      throw new HttpError(400, "previousResponseId 无效");
    }
    previousResponseId = value.previousResponseId;
  }

  const hasMessage = value.message !== undefined && value.message !== null;
  const hasToolResults =
    value.toolResults !== undefined && value.toolResults !== null;
  if (hasMessage === hasToolResults) {
    throw new HttpError(400, "message 与 toolResults 必须且只能提供一个");
  }

  const images = parseImages(value.images);
  if (images.length > 0 && !PROVIDER_DEFINITIONS[provider].supportsImages) {
    throw new HttpError(
      400,
      `${PROVIDER_DEFINITIONS[provider].title} 当前服务不支持图片输入`
    );
  }
  if (hasMessage) {
    if (typeof value.message !== "string") {
      throw new HttpError(400, "message 必须是字符串");
    }
    const message = value.message.trim();
    if (message.length > 4_000) {
      throw new HttpError(400, "message 不能超过 4000 个字符");
    }
    if (!message && images.length === 0) {
      throw new HttpError(400, "message 不能为空");
    }
    return {
      ...(previousResponseId ? { previousResponseId } : {}),
      currentDate: value.currentDate,
      provider,
      model,
      ...(baseURL ? { baseURL } : {}),
      message,
      ...(images.length > 0 ? { images } : {})
    };
  }

  if (images.length > 0) {
    throw new HttpError(400, "图片只能随首轮 message 发送");
  }
  if (!previousResponseId) {
    throw new HttpError(400, "toolResults 必须同时提供 previousResponseId");
  }
  if (
    !Array.isArray(value.toolResults) ||
    value.toolResults.length < 1 ||
    value.toolResults.length > 5
  ) {
    throw new HttpError(400, "toolResults 必须包含 1 到 5 个结果");
  }
  const toolResults: Array<{ callId: string; output: string }> = [];
  for (const item of value.toolResults) {
    if (!isRecord(item)) {
      throw new HttpError(400, "toolResults 项必须是对象");
    }
    if (
      Object.keys(item).length !== 2 ||
      !Object.hasOwn(item, "callId") ||
      !Object.hasOwn(item, "output")
    ) {
      throw new HttpError(400, "toolResults 项字段无效");
    }
    if (
      typeof item.callId !== "string" ||
      !/^[A-Za-z0-9_.:-]{1,200}$/.test(item.callId)
    ) {
      throw new HttpError(400, "toolResults.callId 无效");
    }
    if (
      typeof item.output !== "string" ||
      item.output.length < 1 ||
      item.output.length > 150_000
    ) {
      throw new HttpError(400, "toolResults.output 长度无效");
    }
    let outputJSON: unknown;
    try {
      outputJSON = JSON.parse(item.output);
    } catch {
      throw new HttpError(400, "toolResults.output 必须是 JSON");
    }
    if (!isRecord(outputJSON)) {
      throw new HttpError(400, "toolResults.output 必须是 JSON 对象");
    }
    toolResults.push({ callId: item.callId, output: item.output });
  }
  return {
    previousResponseId,
    currentDate: value.currentDate,
    provider,
    model,
    ...(baseURL ? { baseURL } : {}),
    toolResults
  };
}

function parseImages(value: unknown): AgentImageInput[] {
  if (value === undefined || value === null) {
    return [];
  }
  if (!Array.isArray(value) || value.length > MAX_IMAGES) {
    throw new HttpError(400, "images 最多包含 3 张图片");
  }
  const images: AgentImageInput[] = [];
  let totalBytes = 0;
  for (const item of value) {
    if (!isRecord(item) || Object.keys(item).length !== 2) {
      throw new HttpError(400, "images 项字段无效");
    }
    if (
      typeof item.mediaType !== "string" ||
      !ALLOWED_IMAGE_TYPES.has(item.mediaType as AgentImageMediaType) ||
      typeof item.dataBase64 !== "string" ||
      item.dataBase64.length === 0 ||
      item.dataBase64.length > 3_000_000 ||
      item.dataBase64.length % 4 !== 0 ||
      !/^[A-Za-z0-9+/]+={0,2}$/.test(item.dataBase64)
    ) {
      throw new HttpError(400, "图片数据或格式无效");
    }
    const data = Buffer.from(item.dataBase64, "base64");
    if (data.length === 0 || data.length > MAX_IMAGE_BYTES) {
      throw new HttpError(400, "单张图片不能超过 2 MB");
    }
    totalBytes += data.length;
    if (totalBytes > MAX_TOTAL_IMAGE_BYTES) {
      throw new HttpError(400, "图片总大小不能超过 5 MB");
    }
    images.push({
      mediaType: item.mediaType as AgentImageMediaType,
      dataBase64: item.dataBase64
    });
  }
  return images;
}

function resolveAPIKey(
  request: IncomingMessage,
  provider: AgentProviderId,
  fallbackKeys: Partial<Record<AgentProviderId, string>>
): string {
  const rawHeader = request.headers["x-agent-api-key"];
  if (Array.isArray(rawHeader)) {
    throw new HttpError(400, "X-Agent-API-Key 无效");
  }
  let customKey: string;
  try {
    customKey = validateProviderAPIKey(rawHeader);
  } catch {
    throw new HttpError(400, "X-Agent-API-Key 无效");
  }
  if (customKey) {
    return customKey;
  }
  const fallback = fallbackKeys[provider]?.trim() ?? "";
  if (!fallback) {
    throw new HttpError(400, "未配置该服务商的 API Key");
  }
  return fallback;
}

async function readBody(
  request: IncomingMessage,
  maxBodyBytes: number
): Promise<string> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of request) {
    const buffer = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
    size += buffer.length;
    if (size > maxBodyBytes) {
      throw new HttpError(413, "请求体过大");
    }
    chunks.push(buffer);
  }
  return Buffer.concat(chunks).toString("utf8");
}

function isAuthorized(header: string | undefined, expectedToken: string): boolean {
  if (!header?.startsWith("Bearer ")) {
    return false;
  }
  const provided = Buffer.from(header.slice(7), "utf8");
  const expected = Buffer.from(expectedToken, "utf8");
  if (provided.length !== expected.length) {
    return false;
  }
  return timingSafeEqual(provided, expected);
}

function sendJson(response: ServerResponse, status: number, payload: unknown): void {
  if (response.headersSent) {
    return;
  }
  const body = Buffer.from(JSON.stringify(payload), "utf8");
  response.statusCode = status;
  response.setHeader("Content-Type", "application/json; charset=utf-8");
  response.setHeader("Content-Length", body.length);
  response.setHeader("Cache-Control", "no-store");
  response.setHeader("X-Content-Type-Options", "nosniff");
  response.end(body);
}

function statusForProviderError(error: AgentProviderError): number {
  switch (error.code) {
    case "missing_api_key":
    case "invalid_base_url":
    case "invalid_request":
      return 400;
    case "conversation_expired":
      return 409;
    case "timeout":
      return 504;
    case "upstream_http":
      return error.status === 429 || error.status === 503 ? 503 : 502;
    default:
      return 502;
  }
}

function messageForProviderError(error: AgentProviderError): string {
  switch (error.code) {
    case "missing_api_key":
      return "未配置该服务商的 API Key";
    case "invalid_base_url":
      return "模型服务地址无效或不允许访问";
    case "invalid_request":
      return "Agent 请求无效";
    case "conversation_expired":
      return "对话上下文已失效，请开始新对话";
    case "timeout":
      return "Agent 上游请求超时，请稍后重试";
    case "upstream_http":
      if (error.status === 401 || error.status === 403) {
        return "模型服务认证失败，请检查 API Key";
      }
      if (error.status === 429 || error.status === 503) {
        return "Agent 服务繁忙，请稍后重试";
      }
      if (error.status === 400 || error.status === 404 || error.status === 422) {
        return "模型服务拒绝了请求，请检查模型和服务配置";
      }
      return "Agent 服务暂时不可用";
    case "unsupported_tool":
      return "Agent 上游尝试调用不允许的工具";
    default:
      return "Agent 服务暂时不可用";
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

async function runFromEnvironment(): Promise<void> {
  const { config } = await import("dotenv");
  config();

  const proxyToken = process.env.AGENT_PROXY_TOKEN?.trim() ?? "";
  if (!proxyToken) {
    throw new Error("AGENT_PROXY_TOKEN 为必填环境变量");
  }
  if (proxyToken.length < 16) {
    throw new Error("AGENT_PROXY_TOKEN 至少需要 16 个字符");
  }

  const providerAPIKeys: Partial<Record<AgentProviderId, string>> = {};
  if (process.env.OPENAI_API_KEY?.trim()) {
    providerAPIKeys.openai = process.env.OPENAI_API_KEY.trim();
  }
  if (process.env.ANTHROPIC_API_KEY?.trim()) {
    providerAPIKeys.anthropic = process.env.ANTHROPIC_API_KEY.trim();
  }
  const qwenKey =
    process.env.QWEN_API_KEY?.trim() || process.env.DASHSCOPE_API_KEY?.trim() || "";
  if (qwenKey) {
    providerAPIKeys.qwen = qwenKey;
  }
  if (process.env.DEEPSEEK_API_KEY?.trim()) {
    providerAPIKeys.deepseek = process.env.DEEPSEEK_API_KEY.trim();
  }
  if (process.env.OPENAI_COMPATIBLE_API_KEY?.trim()) {
    providerAPIKeys.openai_compatible =
      process.env.OPENAI_COMPATIBLE_API_KEY.trim();
  }

  const host = process.env.HOST?.trim() || "127.0.0.1";
  const port = parsePort(process.env.PORT);
  const defaultModel =
    process.env.OPENAI_MODEL?.trim() || PROVIDER_DEFINITIONS.openai.defaultModel;
  const upstreamBaseURL = process.env.OPENAI_BASE_URL?.trim() || undefined;

  const server = createAgentServer({
    proxyToken,
    model: defaultModel,
    providerAPIKeys,
    host,
    port,
    ...(upstreamBaseURL ? { upstreamBaseURL } : {}),
    logger: {
      error(event, details) {
        console.error(JSON.stringify({ event, ...details }));
      }
    }
  });
  server.on("error", (error) => {
    console.error(JSON.stringify({ event: "server_error", code: error.name }));
    process.exitCode = 1;
  });
  server.listen(port, host, () => {
    console.log(`DingLi Agent proxy listening on http://${host}:${port}`);
  });
}

function parsePort(rawValue: string | undefined): number {
  if (!rawValue?.trim()) {
    return 8788;
  }
  const value = Number(rawValue);
  if (!Number.isInteger(value) || value < 1 || value > 65_535) {
    throw new Error("PORT 必须是 1 到 65535 的整数");
  }
  return value;
}

const isMain =
  typeof process.argv[1] === "string" &&
  pathToFileURL(resolve(process.argv[1])).href === import.meta.url;

if (isMain) {
  void runFromEnvironment().catch((error: unknown) => {
    const message =
      error instanceof Error ? error.message : "Agent 代理启动失败";
    console.error(message);
    process.exitCode = 1;
  });
}
