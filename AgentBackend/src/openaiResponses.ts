import { providerEndpoint } from "./providerCatalog.js";
import { AgentProviderError } from "./providerError.js";
import {
  buildSystemInstructions,
  isAllowedToolName,
  TOOL_DEFINITIONS
} from "./toolPolicy.js";
import type {
  AgentProviderAdapter,
  AgentToolCall,
  FetchLike,
  OpenAIInputItem,
  OpenAIResponsePayload,
  OpenAIResponsesRequest,
  ProviderAdapterInput,
  ProviderAdapterOutput
} from "./types.js";

export interface OpenAIResponsesAdapterOptions {
  fetchImpl?: FetchLike;
  timeoutMs?: number;
}

export class OpenAIResponsesAdapter implements AgentProviderAdapter {
  readonly provider = "openai" as const;
  readonly stateful = false;
  private readonly fetchImpl: FetchLike;
  private readonly timeoutMs: number;

  constructor(options: OpenAIResponsesAdapterOptions = {}) {
    this.fetchImpl = options.fetchImpl ?? fetch;
    this.timeoutMs = options.timeoutMs ?? 55_000;
  }

  async createTurn(input: ProviderAdapterInput): Promise<ProviderAdapterOutput> {
    const requestBody = buildRequestBody(input);
    const controller = new AbortController();
    let didTimeout = false;
    const timeout = setTimeout(() => {
      didTimeout = true;
      controller.abort();
    }, this.timeoutMs);

    let response: Response;
    try {
      response = await this.fetchImpl(
        providerEndpoint(input.baseURL, "responses"),
        {
          method: "POST",
          headers: {
            Authorization: `Bearer ${input.apiKey}`,
            "Content-Type": "application/json",
            Accept: "application/json"
          },
          body: JSON.stringify(requestBody),
          signal: controller.signal,
          redirect: "error"
        }
      );
    } catch {
      if (didTimeout) {
        throw new AgentProviderError("timeout");
      }
      throw new AgentProviderError("network");
    } finally {
      clearTimeout(timeout);
    }

    const payload = await readJSONResponse(response);
    return parseOpenAIResponse(payload);
  }
}

function buildRequestBody(input: ProviderAdapterInput): OpenAIResponsesRequest {
  let responseInput: OpenAIInputItem[];
  if (typeof input.message === "string" || (input.images?.length ?? 0) > 0) {
    const content: Extract<
      OpenAIInputItem,
      { role: "user" }
    >["content"] = [];
    const message = input.message?.trim() ?? "";
    if (message) {
      content.push({ type: "input_text", text: message });
    }
    for (const image of input.images ?? []) {
      content.push({
        type: "input_image",
        image_url: `data:${image.mediaType};base64,${image.dataBase64}`,
        detail: "auto"
      });
    }
    responseInput = [{ role: "user", content }];
  } else if (input.toolResults && input.toolResults.length > 0) {
    responseInput = input.toolResults.map((result) => ({
      type: "function_call_output" as const,
      call_id: result.callId,
      output: result.output
    }));
  } else {
    throw new AgentProviderError("invalid_request");
  }

  const request: OpenAIResponsesRequest = {
    model: input.model,
    instructions: buildSystemInstructions(input.currentDate),
    input: responseInput,
    tools: [...TOOL_DEFINITIONS],
    tool_choice: "auto",
    parallel_tool_calls: false,
    store: true
  };
  if (input.previousResponseId) {
    request.previous_response_id = input.previousResponseId;
  }
  return request;
}

async function readJSONResponse(response: Response): Promise<OpenAIResponsePayload> {
  let rawBody: string;
  try {
    rawBody = await response.text();
  } catch {
    throw new AgentProviderError("network");
  }
  if (rawBody.length > 2_000_000) {
    throw new AgentProviderError("invalid_response");
  }
  if (!response.ok) {
    throw new AgentProviderError("upstream_http", response.status);
  }
  try {
    const parsed: unknown = JSON.parse(rawBody);
    if (!isRecord(parsed)) {
      throw new Error("not_object");
    }
    return parsed as OpenAIResponsePayload;
  } catch {
    throw new AgentProviderError("invalid_response");
  }
}

export function parseOpenAIResponse(
  payload: OpenAIResponsePayload
): ProviderAdapterOutput {
  if (
    typeof payload.id !== "string" ||
    !payload.id.trim() ||
    payload.id.length > 200
  ) {
    throw new AgentProviderError("invalid_response");
  }
  if (payload.error !== undefined && payload.error !== null) {
    throw new AgentProviderError("invalid_response");
  }
  if (payload.status && payload.status !== "completed") {
    throw new AgentProviderError("invalid_response");
  }

  const messageParts: string[] = [];
  const toolCalls: AgentToolCall[] = [];
  const output = Array.isArray(payload.output) ? payload.output : [];

  for (const item of output) {
    if (!isRecord(item)) {
      continue;
    }
    if (item.type === "message" && Array.isArray(item.content)) {
      for (const part of item.content) {
        if (
          isRecord(part) &&
          part.type === "output_text" &&
          typeof part.text === "string"
        ) {
          messageParts.push(part.text);
        }
      }
      continue;
    }

    if (item.type === "function_call") {
      toolCalls.push(parseToolCall(item));
      if (toolCalls.length > 5) {
        throw new AgentProviderError("invalid_response");
      }
    }
  }

  const message = normalizeMessage(messageParts.join("\n\n"));
  if (!message && toolCalls.length === 0) {
    throw new AgentProviderError("invalid_response");
  }
  return {
    responseId: payload.id,
    message,
    toolCalls
  };
}

function parseToolCall(item: Record<string, unknown>): AgentToolCall {
  if (
    typeof item.call_id !== "string" ||
    !item.call_id.trim() ||
    item.call_id.length > 200 ||
    typeof item.name !== "string" ||
    typeof item.arguments !== "string" ||
    item.arguments.length > 20_000
  ) {
    throw new AgentProviderError("invalid_response");
  }
  if (!isAllowedToolName(item.name)) {
    throw new AgentProviderError("unsupported_tool");
  }
  if (!isJSONObject(item.arguments)) {
    throw new AgentProviderError("invalid_response");
  }
  return {
    callId: item.call_id,
    name: item.name,
    arguments: item.arguments
  };
}

export function normalizeMessage(value: string): string | null {
  const trimmed = value.trim();
  if (trimmed.length > 50_000) {
    throw new AgentProviderError("invalid_response");
  }
  return trimmed || null;
}

export function isJSONObject(value: string): boolean {
  try {
    return isRecord(JSON.parse(value));
  } catch {
    return false;
  }
}

export function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}
