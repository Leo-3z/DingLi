export const AGENT_PROVIDERS = [
  "openai",
  "anthropic",
  "qwen",
  "deepseek",
  "openai_compatible"
] as const;

export type AgentProviderId = (typeof AGENT_PROVIDERS)[number];

export const AGENT_TOOL_NAMES = [
  "query_date_events",
  "query_date_shift",
  "query_upcoming_week",
  "query_next_rest_day",
  "generate_weekly_summary",
  "propose_shift_change",
  "propose_shift_restore",
  "query_proactive_settings",
  "propose_proactive_settings"
] as const;

export type AgentToolName = (typeof AGENT_TOOL_NAMES)[number];

export interface AgentToolCall {
  callId: string;
  name: string;
  arguments: string;
}

export interface AgentToolResult {
  callId: string;
  output: string;
}

export interface AgentTurnResult {
  responseId: string;
  message: string | null;
  toolCalls: AgentToolCall[];
}

export type AgentImageMediaType = "image/jpeg" | "image/png" | "image/webp";

export interface AgentImageInput {
  mediaType: AgentImageMediaType;
  dataBase64: string;
}

export interface OpenAIFunctionTool {
  type: "function";
  name: AgentToolName;
  description: string;
  strict: true;
  parameters: {
    type: "object";
    properties: Record<string, unknown>;
    required: string[];
    additionalProperties: false;
  };
}

export type OpenAIInputItem =
  | {
      role: "user";
      content: Array<
        | { type: "input_text"; text: string }
        | { type: "input_image"; image_url: string; detail: "auto" }
      >;
    }
  | {
      type: "function_call_output";
      call_id: string;
      output: string;
    };

export interface OpenAIResponsesRequest {
  model: string;
  instructions: string;
  input: OpenAIInputItem[];
  tools: OpenAIFunctionTool[];
  tool_choice: "auto";
  parallel_tool_calls: false;
  store: true;
  previous_response_id?: string;
}

export interface OpenAIOutputContentPart {
  type?: string;
  text?: string;
}

export interface OpenAIOutputItem {
  type?: string;
  call_id?: string;
  name?: string;
  arguments?: string;
  content?: OpenAIOutputContentPart[];
}

export interface OpenAIResponsePayload {
  id?: string;
  status?: string;
  error?: unknown;
  output?: OpenAIOutputItem[];
}

export interface ProviderAdapterInput {
  provider: AgentProviderId;
  model: string;
  baseURL: string;
  apiKey: string;
  previousResponseId?: string;
  currentDate: string;
  message?: string;
  images?: AgentImageInput[];
  toolResults?: AgentToolResult[];
  conversation?: unknown;
}

export interface ProviderAdapterOutput {
  responseId?: string;
  message: string | null;
  toolCalls: AgentToolCall[];
  conversation?: unknown;
}

export interface AgentProviderAdapter {
  readonly provider: AgentProviderId;
  readonly stateful: boolean;
  createTurn(input: ProviderAdapterInput): Promise<ProviderAdapterOutput>;
}

export type FetchLike = typeof fetch;

export interface Logger {
  error(event: string, details?: Record<string, string | number>): void;
}

export const silentLogger: Logger = {
  error() {}
};
