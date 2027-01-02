import { lookup } from "node:dns/promises";
import { isIP } from "node:net";

import { AgentProviderError } from "./providerError.js";
import type { AgentProviderId } from "./types.js";

export interface ProviderDefinition {
  id: AgentProviderId;
  title: string;
  defaultModel: string;
  defaultBaseURL: string | null;
  supportsImages: boolean;
}

export const PROVIDER_DEFINITIONS: Record<AgentProviderId, ProviderDefinition> = {
  openai: {
    id: "openai",
    title: "OpenAI",
    defaultModel: "gpt-4.1-mini",
    defaultBaseURL: "https://api.openai.com/v1",
    supportsImages: true
  },
  anthropic: {
    id: "anthropic",
    title: "Anthropic",
    defaultModel: "claude-sonnet-4-20250514",
    defaultBaseURL: "https://api.anthropic.com/v1",
    supportsImages: true
  },
  qwen: {
    id: "qwen",
    title: "通义千问",
    defaultModel: "qwen-vl-max",
    defaultBaseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1",
    supportsImages: true
  },
  deepseek: {
    id: "deepseek",
    title: "DeepSeek",
    defaultModel: "deepseek-chat",
    defaultBaseURL: "https://api.deepseek.com/v1",
    supportsImages: false
  },
  openai_compatible: {
    id: "openai_compatible",
    title: "OpenAI 兼容接口",
    defaultModel: "gpt-4o-mini",
    defaultBaseURL: null,
    supportsImages: true
  }
};

export function isAgentProviderId(value: unknown): value is AgentProviderId {
  return (
    typeof value === "string" &&
    Object.hasOwn(PROVIDER_DEFINITIONS, value)
  );
}

export function validateModelId(value: unknown): value is string {
  return (
    typeof value === "string" &&
    /^[A-Za-z0-9][A-Za-z0-9._:/-]{0,119}$/.test(value)
  );
}

export function validateProviderAPIKey(rawValue: string | undefined): string {
  if (rawValue === undefined) {
    return "";
  }
  const trimmed = rawValue.trim();
  if (
    trimmed.length > 512 ||
    /[\u0000-\u001f\u007f]/.test(trimmed)
  ) {
    throw new AgentProviderError("invalid_request");
  }
  return trimmed;
}

export async function resolveProviderBaseURL(
  provider: AgentProviderId,
  requestedBaseURL: string | undefined,
  overrideBaseURL: string | undefined,
  allowUnsafeProviderURLs: boolean
): Promise<string> {
  if (provider !== "openai_compatible") {
    const fixed = overrideBaseURL ?? PROVIDER_DEFINITIONS[provider].defaultBaseURL;
    if (!fixed) {
      throw new AgentProviderError("invalid_base_url");
    }
    return normalizeURL(fixed, false, allowUnsafeProviderURLs);
  }

  if (!requestedBaseURL?.trim()) {
    throw new AgentProviderError("invalid_base_url");
  }
  return normalizeURL(requestedBaseURL, true, allowUnsafeProviderURLs);
}

function buildEndpoint(baseURL: string, path: string): string {
  return `${baseURL.replace(/\/+$/, "")}/${path.replace(/^\/+/, "")}`;
}

export function providerEndpoint(
  baseURL: string,
  path: "responses" | "messages" | "chat/completions"
): string {
  return buildEndpoint(baseURL, path);
}

async function normalizeURL(
  rawValue: string,
  requireDynamicValidation: boolean,
  allowUnsafeProviderURLs: boolean
): Promise<string> {
  let components: URL;
  try {
    components = new URL(rawValue.trim());
  } catch {
    throw new AgentProviderError("invalid_base_url");
  }
  if (
    components.protocol !== "https:" ||
    !components.hostname ||
    components.username ||
    components.password ||
    components.search ||
    components.hash
  ) {
    throw new AgentProviderError("invalid_base_url");
  }
  if (requireDynamicValidation && !allowUnsafeProviderURLs) {
    await assertPublicHostname(components.hostname);
  } else if (!allowUnsafeProviderURLs) {
    const hostname = components.hostname.toLowerCase().replace(/^\[|\]$/g, "");
    if (
      isPrivateHostname(hostname) ||
      (isIP(hostname) !== 0 && isPrivateAddress(hostname))
    ) {
      throw new AgentProviderError("invalid_base_url");
    }
  }
  components.pathname = components.pathname.replace(/\/+$/, "");
  return components.toString().replace(/\/+$/, "");
}

async function assertPublicHostname(hostname: string): Promise<void> {
  const normalized = hostname.toLowerCase().replace(/^\[|\]$/g, "");
  if (isPrivateHostname(normalized)) {
    throw new AgentProviderError("invalid_base_url");
  }
  if (isIP(normalized)) {
    if (isPrivateAddress(normalized)) {
      throw new AgentProviderError("invalid_base_url");
    }
    return;
  }
  let addresses: Array<{ address: string }>;
  try {
    addresses = await lookup(normalized, { all: true, verbatim: true });
  } catch {
    throw new AgentProviderError("invalid_base_url");
  }
  if (
    addresses.length === 0 ||
    addresses.some((entry) => isPrivateAddress(entry.address))
  ) {
    throw new AgentProviderError("invalid_base_url");
  }
}

function isPrivateHostname(hostname: string): boolean {
  const host = hostname.toLowerCase().replace(/^\[|\]$/g, "");
  return (
    host === "localhost" ||
    host.endsWith(".localhost") ||
    host.endsWith(".local") ||
    host.endsWith(".internal")
  );
}

function isPrivateAddress(address: string): boolean {
  const normalized = address.toLowerCase();
  if (
    normalized === "::1" ||
    normalized === "::" ||
    normalized.startsWith("fc") ||
    normalized.startsWith("fd") ||
    normalized.startsWith("fe8") ||
    normalized.startsWith("fe9") ||
    normalized.startsWith("fea") ||
    normalized.startsWith("feb") ||
    normalized.startsWith("ff")
  ) {
    return true;
  }
  if (normalized.startsWith("::ffff:")) {
    return isPrivateIPv4(normalized.slice(7));
  }
  return isPrivateIPv4(normalized);
}

function isPrivateIPv4(address: string): boolean {
  const parts = address.split(".");
  if (parts.length !== 4) {
    return false;
  }
  const octets = parts.map(Number);
  if (octets.some((value) => !Number.isInteger(value) || value < 0 || value > 255)) {
    return false;
  }
  const [a, b] = octets as [number, number, number, number];
  return (
    a === 0 ||
    a === 10 ||
    a === 127 ||
    (a === 100 && b >= 64 && b <= 127) ||
    (a === 169 && b === 254) ||
    (a === 172 && b >= 16 && b <= 31) ||
    (a === 192 && b === 168) ||
    (a === 198 && (b === 18 || b === 19)) ||
    a >= 224
  );
}
