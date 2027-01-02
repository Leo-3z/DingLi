import { providerEndpoint } from "./providerCatalog.js";
import { AgentProviderError } from "./providerError.js";
import {
  buildSystemInstructions,
  isAllowedToolName,
  TOOL_DEFINITIONS
} from "./toolPolicy.js";
import type {
  AgentProviderAdapter,
  AgentProviderId,
  AgentToolCall,
  FetchLike,
  ProviderAdapterInput,
  ProviderAdapterOutput
} from "./types.js";
import {
  isJSONObject,
  isRecord,
  normalizeMessage
} from "./openaiResponses.js";

interface CompatibleConversation {
  messages: CompatibleMessage[];
}

interface CompatibleMessage {
  role: "user" | "assistant" | "tool";
  content: string | Array<Record<string, unknown>> | null;
  tool_call_id?: string;
  tool_calls?: Array<{
    id: string;
    type: "function";
    function: { name: string; arguments: string };
  }>;
}

export interface OpenAICompatibleAdapterOptions {
  fetchImpl?: FetchLike;
  timeoutMs?: number;
}

export class OpenAICompatibleAdapter implements AgentProviderAdapter {
  readonly provider: AgentProviderId;
  readonly stateful = true;
  protected readonly fetchImpl: FetchLike;
  protected readonly timeoutMs: number;

  constructor(
    provider: "qwen" | "deepseek" | "openai_compatible" = "qwen",
    options: OpenAICompatibleAdapterOptions = {}
  ) {
    this.provider = provider;
    this.fetchImpl = options.fetchImpl ?? fetch;
    this.timeoutMs = options.timeoutMs ?? 55_000;
  }

  async createTurn(input: ProviderAdapterInput): Promise<ProviderAdapterOutput> {
    const conversation = parseConversation(input.conversation);
    const messages = [...conversation.messages];

    if (typeof input.message === "string" || (input.images?.length ?? 0) > 0) {
      messages.push(buildUserMessage(input.message, input.images));
    } else if (input.toolResults && input.toolResults.length > 0) {
      for (const result of input.toolResults) {
        messages.push({
          role: "tool",
          tool_call_id: result.callId,
          content: result.output
        });
      }
    } else {
      throw new AgentProviderError("invalid_request");
    }

    const payload = await this.post(
      input.baseURL,
      input.apiKey,
      {
        model: input.model,
        messages: [
          {
            role: "system",
            content: buildSystemInstructions(input.currentDate)
          },
          ...messages
        ],
        tools: TOOL_DEFINITIONS.map((tool) => ({
          type: "function",
          function: {
            name: tool.name,
            description: tool.description,
            parameters: tool.parameters
          }
        })),
        tool_choice: "auto",
        stream: false
      }
    );
    const parsed = parseCompatibleResponse(payload);
    const assistantMessage: CompatibleMessage = {
      role: "assistant",
      content: parsed.message,
      ...(parsed.toolCalls.length > 0
        ? {
            tool_calls: parsed.toolCalls.map((call) => ({
              id: call.callId,
              type: "function" as const,
              function: {
                name: call.name,
                arguments: call.arguments
              }
            }))
          }
        : {})
    };
    messages.push(assistantMessage);
    return {
      message: parsed.message,
      toolCalls: parsed.toolCalls,
      conversation: { messages } satisfies CompatibleConversation
    };
  }

  private async post(
    baseURL: string,
    apiKey: string,
    body: Record<string, unknown>
  ): Promise<unknown> {
    const controller = new AbortController();
    let didTimeout = false;
    const timeout = setTimeout(() => {
      didTimeout = true;
      controller.abort();
    }, this.timeoutMs);

    let response: Response;
    try {
      response = await this.fetchImpl(providerEndpoint(baseURL, "chat/completions"), {
        method: "POST",
        headers: {
          Authorization: `Bearer ${apiKey}`,
          "Content-Type": "application/json",
          Accept: "application/json"
        },
        body: JSON.stringify(body),
        signal: controller.signal,
        redirect: "error"
      });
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
): CompatibleMessage {
  const trimmed = text?.trim() ?? "";
  if (!images || images.length === 0) {
    if (!trimmed) {
      throw new AgentProviderError("invalid_request");
    }
    return { role: "user", content: trimmed };
  }
  const content: Array<Record<string, unknown>> = [];
  if (trimmed) {
    content.push({ type: "text", text: trimmed });
  }
  for (const image of images) {
    content.push({
      type: "image_url",
      image_url: {
        url: `data:${image.mediaType};base64,${image.dataBase64}`
      }
    });
  }
  return { role: "user", content };
}

function parseConversation(value: unknown): CompatibleConversation {
  if (!isRecord(value) || !Array.isArray(value.messages)) {
    return { messages: [] };
  }
  return { messages: value.messages as CompatibleMessage[] };
}

function parseCompatibleResponse(
  payload: unknown
): Pick<ProviderAdapterOutput, "message" | "toolCalls"> {
  if (!isRecord(payload) || !Array.isArray(payload.choices) || payload.choices.length === 0) {
    throw new AgentProviderError("invalid_response");
  }
  const firstChoice = payload.choices[0];
  if (!isRecord(firstChoice) || !isRecord(firstChoice.message)) {
    throw new AgentProviderError("invalid_response");
  }
  const message = firstChoice.message;
  const textParts = extractTextParts(message.content);
  const normalizedMessage = normalizeMessage(textParts.join("\n"));
  const toolCalls: AgentToolCall[] = [];

  if (message.tool_calls !== undefined) {
    if (!Array.isArray(message.tool_calls)) {
      throw new AgentProviderError("invalid_response");
    }
    for (const toolCall of message.tool_calls) {
      toolCalls.push(parseCompatibleToolCall(toolCall));
      if (toolCalls.length > 5) {
        throw new AgentProviderError("invalid_response");
      }
    }
  }

  if (!normalizedMessage && toolCalls.length === 0) {
    throw new AgentProviderError("invalid_response");
  }
  return {
    message: normalizedMessage,
    toolCalls
  };
}

function extractTextParts(content: unknown): string[] {
  if (typeof content === "string") {
    return [content];
  }
  if (!Array.isArray(content)) {
    return [];
  }
  const parts: string[] = [];
  for (const part of content) {
    if (
      isRecord(part) &&
      (part.type === "text" || part.type === "output_text") &&
      typeof part.text === "string"
    ) {
      parts.push(part.text);
    }
  }
  return parts;
}

function parseCompatibleToolCall(value: unknown): AgentToolCall {
  if (!isRecord(value) || !isRecord(value.function)) {
    throw new AgentProviderError("invalid_response");
  }
  const functionCall = value.function;
  if (
    typeof value.id !== "string" ||
    !value.id.trim() ||
    value.id.length > 200 ||
    typeof functionCall.name !== "string" ||
    typeof functionCall.arguments !== "string" ||
    functionCall.arguments.length > 20_000
  ) {
    throw new AgentProviderError("invalid_response");
  }
  if (!isAllowedToolName(functionCall.name)) {
    throw new AgentProviderError("unsupported_tool");
  }
  if (!isJSONObject(functionCall.arguments)) {
    throw new AgentProviderError("invalid_response");
  }
  return {
    callId: value.id,
    name: functionCall.name,
    arguments: functionCall.arguments
  };
}
