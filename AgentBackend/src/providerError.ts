export type AgentProviderErrorCode =
  | "network"
  | "timeout"
  | "upstream_http"
  | "invalid_response"
  | "unsupported_tool"
  | "missing_api_key"
  | "invalid_base_url"
  | "conversation_expired"
  | "invalid_request";

export class AgentProviderError extends Error {
  readonly code: AgentProviderErrorCode;
  readonly status: number | undefined;

  constructor(code: AgentProviderErrorCode, status?: number) {
    super(code);
    this.name = "AgentProviderError";
    this.code = code;
    this.status = status;
  }
}
