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
  ProviderAdapterInput,
  ProviderAdapterOutput
} from "./types.js";
import {
  isRecord,
  normalizeMessage
} from "./openaiResponses.js";

interface AnthropicConversation {
  messages: AnthropicMessage[];
}

interface AnthropicMessage {
  role: "user" | "assistant";
  content: Array<Record<string, unknown>>;
}

export interface AnthropicAdapterOptions {
  fetchImpl?: FetchLike;
  timeoutMs?: number;
}

export class AnthropicMessagesAdapter implements AgentProviderAdapter {
  readonly provider = "anthropic" as const;
  readonly stateful = true;
  private readonly fetchImpl: FetchLike;
  private readonly timeoutMs: number;

  constructor(options: AnthropicAdapterOptions = {}) {
    this.fetchImpl = options.fetchImpl ?? fetch;
    this.timeoutMs = options.timeoutMs ?? 55_000;
  }

  async createTurn(input: ProviderAdapterInput): Promise<ProviderAdapterOutput> {
    const conversation = parseConversation(input.conversation);
    const messages = [...conversation.messages];

    if (typeof input.message === "string" || (input.images?.length ?? 0) > 0) {
      messages.push(buildUserMessage(input.message, input.images));
    } else if (input.toolResults && input.toolResults.length > 0) {
      messages.push({
        role: "user",
        content: input.toolResults.map((result) => ({
          type: "tool_result",
          tool_use_id: result.callId,
          content: result.output
        }))
      });
    } else {
      throw new AgentProviderError("invalid_request");
    }

    const payload = await this.post(input, messages);
    const parsed = parseAnthropicResponse(payload);
    messages.push({
      role: "assistant",
      content: parsed.assistantContent
    });
    return {
      message: parsed.message,
      toolCalls: parsed.toolCalls,
      conversation: { messages } satisfies AnthropicConversation
    };
  }

  private async post(
    input: ProviderAdapterInput,
    messages: AnthropicMessage[]
  ): Promise<unknown> {
    const controller = new AbortController();
    let didTimeout = false;
    const timeout = setTimeout(() => {
      didTimeout = true;
      controller.abort();
    }, this.timeoutMs);

    let response: Response;
    try {
      response = await this.fetchImpl(
        providerEndpoint(input.baseURL, "messages"),
        {
          method: "POST",
          headers: {
            "x-api-key": input.apiKey,
            "anthropic-version": "2023-06-01",
            "Content-Type": "application/json",
            Accept: "application/json"
          },
          body: JSON.stringify({
            model: input.model,
            max_tokens: 2048,
            system: buildSystemInstructions(input.currentDate),
            messages,
            tools: TOOL_DEFINITIONS.map((tool) => ({
              name: tool.name,
              description: tool.description,
              input_schema: tool.parameters
            }))
          }),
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
      return JSON.parse(rawBody);
    } catch {
      throw new AgentProviderError("invalid_response");
    }
  }
}

function buildUserMessage(
  text: string | undefined,
  images: ProviderAdapterInput["images"]
): AnthropicMessage {
  const trimmed = text?.trim() ?? "";
  const content: Array<Record<string, unknown>> = [];
  if (trimmed) {
    content.push({ type: "text", text: trimmed });
  }
  for (const image of images ?? []) {
    content.push({
      type: "image",
      source: {
        type: "base64",
        media_type: image.mediaType,
        data: image.dataBase64
      }
    });
  }
  if (content.length === 0) {
    throw new AgentProviderError("invalid_request");
  }
  return { role: "user", content };
}

function parseConversation(value: unknown): AnthropicConversation {
  if (!isRecord(value) || !Array.isArray(value.messages)) {
    return { messages: [] };
  }
  return { messages: value.messages as AnthropicMessage[] };
}

function parseAnthropicResponse(payload: unknown): {
  message: string | null;
  toolCalls: AgentToolCall[];
  assistantContent: Array<Record<string, unknown>>;
} {
  if (
    !isRecord(payload) ||
    !Array.isArray(payload.content) ||
    payload.content.length === 0 ||
    !payload.content.every(isRecord)
  ) {
    throw new AgentProviderError("invalid_response");
  }
  if (payload.stop_reason === "max_tokens") {
    throw new AgentProviderError("invalid_response");
  }

  const textParts: string[] = [];
  const toolCalls: AgentToolCall[] = [];
  for (const block of payload.content) {
    if (block.type === "text" && typeof block.text === "string") {
      textParts.push(block.text);
      continue;
    }
    if (block.type === "tool_use") {
      toolCalls.push(parseAnthropicToolUse(block));
      if (toolCalls.length > 5) {
        throw new AgentProviderError("invalid_response");
      }
    }
  }

  const message = normalizeMessage(textParts.join("\n"));
  if (!message && toolCalls.length === 0) {
    throw new AgentProviderError("invalid_response");
  }
  return {
    message,
    toolCalls,
    assistantContent: payload.content
  };
}

function parseAnthropicToolUse(block: Record<string, unknown>): AgentToolCall {
  if (
    typeof block.id !== "string" ||
    !block.id.trim() ||
    block.id.length > 200 ||
    typeof block.name !== "string" ||
    !isRecord(block.input)
  ) {
    throw new AgentProviderError("invalid_response");
  }
  if (!isAllowedToolName(block.name)) {
    throw new AgentProviderError("unsupported_tool");
  }
  return {
    callId: block.id,
    name: block.name,
    arguments: JSON.stringify(block.input)
  };
}
