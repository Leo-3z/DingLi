import { AnthropicMessagesAdapter } from "./anthropicMessages.js";
import {
  fingerprintAPIKey,
  InMemoryConversationStore,
  type ConversationRecord
} from "./conversationStore.js";
import { OpenAICompatibleAdapter } from "./openAICompatible.js";
import { OpenAIResponsesAdapter } from "./openaiResponses.js";
import {
  resolveProviderBaseURL
} from "./providerCatalog.js";
import { AgentProviderError } from "./providerError.js";
import type {
  AgentImageInput,
  AgentProviderAdapter,
  AgentProviderId,
  AgentToolResult,
  AgentTurnResult,
  FetchLike
} from "./types.js";

export interface ProviderGatewayOptions {
  fetchImpl?: FetchLike;
  timeoutMs?: number;
  allowUnsafeProviderURLs?: boolean;
  baseURLOverrides?: Partial<Record<AgentProviderId, string>>;
  conversationStore?: InMemoryConversationStore;
}

export interface ProviderGatewayTurnRequest {
  provider: AgentProviderId;
  model: string;
  baseURL?: string;
  apiKey: string;
  previousResponseId?: string;
  currentDate: string;
  message?: string;
  images?: AgentImageInput[];
  toolResults?: AgentToolResult[];
}

export interface ProviderGatewayLike {
  createTurn(request: ProviderGatewayTurnRequest): Promise<AgentTurnResult>;
}

export class AgentProviderGateway implements ProviderGatewayLike {
  private readonly adapters: Record<AgentProviderId, AgentProviderAdapter>;
  private readonly conversationStore: InMemoryConversationStore;
  private readonly allowUnsafeProviderURLs: boolean;
  private readonly baseURLOverrides: Partial<Record<AgentProviderId, string>>;

  constructor(options: ProviderGatewayOptions = {}) {
    const common = {
      ...(options.fetchImpl ? { fetchImpl: options.fetchImpl } : {}),
      ...(options.timeoutMs !== undefined ? { timeoutMs: options.timeoutMs } : {})
    };
    this.adapters = {
      openai: new OpenAIResponsesAdapter(common),
      anthropic: new AnthropicMessagesAdapter(common),
      qwen: new OpenAICompatibleAdapter("qwen", common),
      deepseek: new OpenAICompatibleAdapter("deepseek", common),
      openai_compatible: new OpenAICompatibleAdapter("openai_compatible", common)
    };
    this.conversationStore =
      options.conversationStore ?? new InMemoryConversationStore();
    this.allowUnsafeProviderURLs = options.allowUnsafeProviderURLs ?? false;
    this.baseURLOverrides = options.baseURLOverrides ?? {};
  }

  async createTurn(request: ProviderGatewayTurnRequest): Promise<AgentTurnResult> {
    if (!request.apiKey.trim()) {
      throw new AgentProviderError("missing_api_key");
    }
    const adapter = this.adapters[request.provider];
    const baseURL = await resolveProviderBaseURL(
      request.provider,
      request.baseURL,
      this.baseURLOverrides[request.provider],
      this.allowUnsafeProviderURLs
    );

    if (!adapter.stateful) {
      const output = await adapter.createTurn({
        ...request,
        baseURL
      });
      if (!output.responseId) {
        throw new AgentProviderError("invalid_response");
      }
      return {
        responseId: output.responseId,
        message: output.message,
        toolCalls: output.toolCalls
      };
    }

    const previous = this.findCompatiblePreviousRecord(
      request,
      baseURL,
      adapter
    );
    if (request.toolResults && request.toolResults.length > 0 && !previous) {
      throw new AgentProviderError("conversation_expired");
    }

    const output = await adapter.createTurn({
      provider: request.provider,
      model: request.model,
      baseURL,
      apiKey: request.apiKey,
      currentDate: request.currentDate,
      ...(previous?.id ? { previousResponseId: previous.id } : {}),
      ...(request.message !== undefined ? { message: request.message } : {}),
      ...(request.images ? { images: request.images } : {}),
      ...(request.toolResults ? { toolResults: request.toolResults } : {}),
      ...(previous ? { conversation: previous.data } : {})
    });
    if (output.conversation === undefined) {
      throw new AgentProviderError("invalid_response");
    }
    const saved = this.conversationStore.save({
      ...(previous ? { id: previous.id } : {}),
      provider: request.provider,
      model: request.model,
      baseURL,
      apiKey: request.apiKey,
      data: output.conversation
    });
    return {
      responseId: saved.id,
      message: output.message,
      toolCalls: output.toolCalls
    };
  }

  private findCompatiblePreviousRecord(
    request: ProviderGatewayTurnRequest,
    baseURL: string,
    adapter: AgentProviderAdapter
  ): ConversationRecord | undefined {
    if (request.previousResponseId) {
      const previous = this.conversationStore.get(request.previousResponseId);
      if (
        previous &&
        previous.provider === request.provider &&
        previous.model === request.model &&
        previous.baseURL === baseURL &&
        previous.apiKeyFingerprint === fingerprintAPIKey(request.apiKey)
      ) {
        return previous;
      }
      if (!adapter.stateful) {
        return undefined;
      }
      if (request.toolResults && request.toolResults.length > 0) {
        return undefined;
      }
    }
    return undefined;
  }
}
