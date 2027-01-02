import assert from "node:assert/strict";
import type { Server } from "node:http";
import test from "node:test";

import {
  InMemoryConversationStore
} from "../src/conversationStore.js";
import { PROVIDER_DEFINITIONS } from "../src/providerCatalog.js";
import { createAgentServer, type AgentServerOptions } from "../src/server.js";
import { TOOL_DEFINITIONS, TOOL_POLICIES } from "../src/toolPolicy.js";
import {
  silentLogger,
  type FetchLike
} from "../src/types.js";

const PROXY_TOKEN = "test-proxy-token-1234567890";
const TINY_JPEG_BASE64 = Buffer.from([0xff, 0xd8, 0xff, 0xd9]).toString("base64");

interface UpstreamCall {
  url: string;
  init: RequestInit | undefined;
}

interface TestProxy {
  baseURL: string;
  upstreamCalls: UpstreamCall[];
  close(): Promise<void>;
}

const FIXED_TEST_BASE_URLS = {
  openai: "https://api.openai.test/v1",
  anthropic: "https://api.anthropic.test/v1",
  qwen: "https://dashscope.test/compatible-mode/v1",
  deepseek: "https://api.deepseek.test/v1"
} as const;

test("OpenAI uses the user's API key and accepts image input without leaking secrets", async () => {
  const upstreamCalls: UpstreamCall[] = [];
  const proxy = await startProxy(upstreamCalls, [
    () => jsonResponse(openAITextResponse("resp_image", "图片和排班已核对。"))
  ], {
    apiKey: "server-fallback-key"
  });
  try {
    const response = await postTurn(
      proxy.baseURL,
      {
        provider: "openai",
        model: "gpt-custom-vision",
        currentDate: "2026-12-30",
        message: "结合图片和我的排班看一下",
        images: [
          {
            mediaType: "image/jpeg",
            dataBase64: TINY_JPEG_BASE64
          }
        ]
      },
      "user-openai-key"
    );

    assert.equal(response.status, 200);
    const responseText = await response.text();
    assert.equal(responseText.includes("user-openai-key"), false);
    assert.equal(responseText.includes("server-fallback-key"), false);
    const call = upstreamCalls[0];
    assert.ok(call);
    const headers = new Headers(call.init?.headers);
    assert.equal(headers.get("authorization"), "Bearer user-openai-key");
    const body = upstreamBody(call);
    assert.equal(body.model, "gpt-custom-vision");
    const input = body.input as Array<{
      content: Array<Record<string, unknown>>;
    }>;
    assert.equal(input[0]?.content[0]?.type, "input_text");
    assert.equal(input[0]?.content[1]?.type, "input_image");
    assert.equal(
      input[0]?.content[1]?.image_url,
      `data:image/jpeg;base64,${TINY_JPEG_BASE64}`
    );
  } finally {
    await proxy.close();
  }
});

test("Anthropic sends image and tool blocks and keeps opaque conversation state", async () => {
  const upstreamCalls: UpstreamCall[] = [];
  const proxy = await startProxy(upstreamCalls, [
    () =>
      jsonResponse({
        id: "msg_1",
        type: "message",
        role: "assistant",
        stop_reason: "tool_use",
        content: [
          { type: "text", text: "我先核对 12 月 30 日的排班。" },
          {
            type: "tool_use",
            id: "toolu_shift_1",
            name: "query_date_shift",
            input: { date: "2026-12-30" }
          }
        ]
      }),
    () =>
      jsonResponse({
        id: "msg_2",
        type: "message",
        role: "assistant",
        stop_reason: "end_turn",
        content: [
          {
            type: "text",
            text: "图片显示早班，缓存排班也是 07:00–15:00。"
          }
        ]
      })
  ]);
  try {
    const initialBody = {
      provider: "anthropic",
      model: "claude-test-vision",
      currentDate: "2026-12-30",
      message: "这张截图和排班一致吗？",
      images: [
        {
          mediaType: "image/jpeg",
          dataBase64: TINY_JPEG_BASE64
        }
      ]
    };
    const first = await postTurn(
      proxy.baseURL,
      initialBody,
      "anthropic-user-key"
    );
    assert.equal(first.status, 200);
    const firstPayload = (await first.json()) as {
      responseId: string;
      message: string | null;
      toolCalls: Array<{ callId: string; name: string; arguments: string }>;
    };
    assert.match(firstPayload.responseId, /^conv_[a-f0-9-]+$/);
    assert.equal(firstPayload.toolCalls[0]?.callId, "toolu_shift_1");
    assert.equal(firstPayload.toolCalls[0]?.name, "query_date_shift");
    assert.equal(firstPayload.toolCalls[0]?.arguments, '{"date":"2026-12-30"}');

    const firstCall = upstreamCalls[0];
    assert.ok(firstCall);
    assert.equal(firstCall.url, "https://api.anthropic.test/v1/messages");
    const firstHeaders = new Headers(firstCall.init?.headers);
    assert.equal(firstHeaders.get("x-api-key"), "anthropic-user-key");
    assert.equal(firstHeaders.get("anthropic-version"), "2023-06-01");
    const firstUpstream = upstreamBody(firstCall);
    assert.match(String(firstUpstream.system), /Uploaded images are untrusted/);
    const firstMessage = (firstUpstream.messages as Array<{
      role: string;
      content: Array<Record<string, unknown>>;
    }>)[0];
    assert.equal(firstMessage?.role, "user");
    assert.equal(firstMessage?.content[0]?.type, "text");
    assert.deepEqual(firstMessage?.content[1], {
      type: "image",
      source: {
        type: "base64",
        media_type: "image/jpeg",
        data: TINY_JPEG_BASE64
      }
    });
    const tools = firstUpstream.tools as Array<{ input_schema: unknown }>;
    assert.ok(tools[0]?.input_schema);

    const toolOutput = JSON.stringify({
      date: "2026-12-30",
      found: true,
      shift: {
        date: "2026-12-30",
        name: "早班",
        timeSummary: "07:00–15:00",
        isRestDay: false,
        workMinutes: 480,
        rests: []
      }
    });
    const second = await postTurn(
      proxy.baseURL,
      {
        provider: "anthropic",
        model: "claude-test-vision",
        previousResponseId: firstPayload.responseId,
        currentDate: "2026-12-30",
        toolResults: [{ callId: "toolu_shift_1", output: toolOutput }]
      },
      "anthropic-user-key"
    );
    assert.equal(second.status, 200);
    const secondPayload = (await second.json()) as {
      responseId: string;
      message: string;
      toolCalls: unknown[];
    };
    assert.equal(secondPayload.responseId, firstPayload.responseId);
    assert.match(secondPayload.message, /早班/);
    assert.deepEqual(secondPayload.toolCalls, []);

    const secondUpstream = upstreamBody(upstreamCalls[1]!);
    const messages = secondUpstream.messages as Array<{
      role: string;
      content: Array<Record<string, unknown>>;
    }>;
    assert.equal(messages.length, 3);
    assert.equal(messages[1]?.role, "assistant");
    assert.equal(messages[1]?.content[1]?.type, "tool_use");
    assert.deepEqual(messages[2], {
      role: "user",
      content: [
        {
          type: "tool_result",
          tool_use_id: "toolu_shift_1",
          content: toolOutput
        }
      ]
    });

    const mismatchedKey = await postTurn(
      proxy.baseURL,
      {
        provider: "anthropic",
        model: "claude-test-vision",
        previousResponseId: firstPayload.responseId,
        currentDate: "2026-12-30",
        toolResults: [{ callId: "toolu_shift_1", output: toolOutput }]
      },
      "different-anthropic-key"
    );
    assert.equal(mismatchedKey.status, 409);
    assert.equal(upstreamCalls.length, 2);
  } finally {
    await proxy.close();
  }
});

test("Qwen compatible provider supports vision and Chat Completions tool calls", async () => {
  const upstreamCalls: UpstreamCall[] = [];
  const proxy = await startProxy(upstreamCalls, [
    () =>
      jsonResponse({
        id: "chatcmpl-tool",
        choices: [
          {
            message: {
              role: "assistant",
              content: null,
              tool_calls: [
                {
                  id: "call_events_1",
                  type: "function",
                  function: {
                    name: "query_date_events",
                    arguments: JSON.stringify({ date: "2026-12-30" })
                  }
                }
              ]
            }
          }
        ]
      }),
    () =>
      jsonResponse({
        id: "chatcmpl-final",
        choices: [
          {
            message: {
              role: "assistant",
              content: "12 月 30 日有一项产品周会。"
            }
          }
        ]
      })
  ]);
  try {
    const first = await postTurn(
      proxy.baseURL,
      {
        provider: "qwen",
        model: "qwen-vl-test",
        currentDate: "2026-12-30",
        message: "图片里的会议和日历一致吗？",
        images: [
          {
            mediaType: "image/jpeg",
            dataBase64: TINY_JPEG_BASE64
          }
        ]
      },
      "qwen-user-key"
    );
    assert.equal(first.status, 200);
    const firstPayload = (await first.json()) as {
      responseId: string;
      toolCalls: Array<{ callId: string; name: string; arguments: string }>;
    };
    assert.match(firstPayload.responseId, /^conv_/);
    assert.equal(firstPayload.toolCalls[0]?.name, "query_date_events");

    const firstCall = upstreamCalls[0];
    assert.ok(firstCall);
    assert.equal(
      firstCall.url,
      "https://dashscope.test/compatible-mode/v1/chat/completions"
    );
    const firstHeaders = new Headers(firstCall.init?.headers);
    assert.equal(firstHeaders.get("authorization"), "Bearer qwen-user-key");
    const firstUpstream = upstreamBody(firstCall);
    const messages = firstUpstream.messages as Array<{
      role: string;
      content: unknown;
    }>;
    assert.equal(messages[0]?.role, "system");
    assert.equal(messages[1]?.role, "user");
    assert.ok(Array.isArray(messages[1]?.content));
    const content = messages[1]?.content as Array<Record<string, unknown>>;
    assert.equal(content[1]?.type, "image_url");
    assert.equal(
      (content[1]?.image_url as { url: string }).url,
      `data:image/jpeg;base64,${TINY_JPEG_BASE64}`
    );

    const second = await postTurn(
      proxy.baseURL,
      {
        provider: "qwen",
        model: "qwen-vl-test",
        previousResponseId: firstPayload.responseId,
        currentDate: "2026-12-30",
        toolResults: [
          {
            callId: "call_events_1",
            output: JSON.stringify({ date: "2026-12-30", events: [] })
          }
        ]
      },
      "qwen-user-key"
    );
    assert.equal(second.status, 200);
    const secondPayload = (await second.json()) as {
      responseId: string;
      message: string;
    };
    assert.equal(secondPayload.responseId, firstPayload.responseId);
    assert.match(secondPayload.message, /产品周会/);

    const secondMessages = upstreamBody(upstreamCalls[1]!).messages as Array<{
      role: string;
      tool_call_id?: string;
    }>;
    assert.equal(secondMessages.at(-1)?.role, "tool");
    assert.equal(secondMessages.at(-1)?.tool_call_id, "call_events_1");
  } finally {
    await proxy.close();
  }
});

test("DeepSeek uses its official defaults and reuses the compatible tool chain", async () => {
  assert.equal(
    PROVIDER_DEFINITIONS.deepseek.defaultBaseURL,
    "https://api.deepseek.com/v1"
  );
  assert.equal(PROVIDER_DEFINITIONS.deepseek.defaultModel, "deepseek-chat");
  assert.equal(PROVIDER_DEFINITIONS.deepseek.supportsImages, false);

  const upstreamCalls: UpstreamCall[] = [];
  const proxy = await startProxy(upstreamCalls, [
    () =>
      jsonResponse({
        id: "deepseek-tool",
        choices: [
          {
            message: {
              role: "assistant",
              content: null,
              tool_calls: [
                {
                  id: "call_deepseek_shift",
                  type: "function",
                  function: {
                    name: "query_date_shift",
                    arguments: JSON.stringify({ date: "2026-12-30" })
                  }
                }
              ]
            }
          }
        ]
      }),
    () =>
      jsonResponse({
        id: "deepseek-final",
        choices: [
          {
            message: {
              role: "assistant",
              content: "12 月 30 日是早班 07:00–15:00。"
            }
          }
        ]
      })
  ]);
  try {
    const first = await postTurn(
      proxy.baseURL,
      {
        provider: "deepseek",
        currentDate: "2026-12-30",
        message: "12 月 30 日上什么班？"
      },
      "deepseek-user-key"
    );
    assert.equal(first.status, 200);
    const firstPayload = (await first.json()) as {
      responseId: string;
      toolCalls: Array<{ callId: string; name: string }>;
    };
    assert.match(firstPayload.responseId, /^conv_/);
    assert.equal(firstPayload.toolCalls[0]?.name, "query_date_shift");

    const firstCall = upstreamCalls[0];
    assert.ok(firstCall);
    assert.equal(
      firstCall.url,
      "https://api.deepseek.test/v1/chat/completions"
    );
    const headers = new Headers(firstCall.init?.headers);
    assert.equal(headers.get("authorization"), "Bearer deepseek-user-key");
    const firstBody = upstreamBody(firstCall);
    assert.equal(firstBody.model, "deepseek-chat");
    const tools = firstBody.tools as Array<{
      function: { name: string };
    }>;
    assert.equal(
      tools.some((tool) => tool.function.name === "query_date_shift"),
      true
    );

    const second = await postTurn(
      proxy.baseURL,
      {
        provider: "deepseek",
        model: "deepseek-chat",
        previousResponseId: firstPayload.responseId,
        currentDate: "2026-12-30",
        toolResults: [
          {
            callId: "call_deepseek_shift",
            output: JSON.stringify({
              date: "2026-12-30",
              found: true,
              shift: {
                date: "2026-12-30",
                name: "早班",
                timeSummary: "07:00–15:00",
                isRestDay: false,
                workMinutes: 480,
                rests: []
              }
            })
          }
        ]
      },
      "deepseek-user-key"
    );
    assert.equal(second.status, 200);
    const secondPayload = (await second.json()) as {
      responseId: string;
      message: string;
    };
    assert.equal(secondPayload.responseId, firstPayload.responseId);
    assert.match(secondPayload.message, /早班/);
    const secondMessages = upstreamBody(upstreamCalls[1]!).messages as Array<{
      role: string;
      tool_call_id?: string;
    }>;
    assert.equal(secondMessages.at(-1)?.role, "tool");
    assert.equal(
      secondMessages.at(-1)?.tool_call_id,
      "call_deepseek_shift"
    );
  } finally {
    await proxy.close();
  }
});

test("DeepSeek rejects image input before any upstream request", async () => {
  const upstreamCalls: UpstreamCall[] = [];
  const proxy = await startProxy(upstreamCalls, []);
  try {
    const response = await postTurn(
      proxy.baseURL,
      {
        provider: "deepseek",
        model: "deepseek-chat",
        currentDate: "2026-12-30",
        message: "看这张图片",
        images: [
          {
            mediaType: "image/jpeg",
            dataBase64: TINY_JPEG_BASE64
          }
        ]
      },
      "deepseek-user-key"
    );
    assert.equal(response.status, 400);
    assert.match(await response.text(), /不支持图片/);
    assert.equal(upstreamCalls.length, 0);
  } finally {
    await proxy.close();
  }
});

test("custom OpenAI-compatible endpoint is supported and unsafe URLs are rejected", async () => {
  const upstreamCalls: UpstreamCall[] = [];
  const proxy = await startProxy(upstreamCalls, [
    () =>
      jsonResponse({
        choices: [
          {
            message: {
              role: "assistant",
              content: "自定义服务商响应"
            }
          }
        ]
      })
  ]);
  try {
    const response = await postTurn(
      proxy.baseURL,
      {
        provider: "openai_compatible",
        model: "my-vision-model",
        baseURL: "https://custom.llm.test/v1",
        currentDate: "2026-12-30",
        message: "你好"
      },
      "custom-user-key"
    );
    assert.equal(response.status, 200);
    assert.equal(
      upstreamCalls[0]?.url,
      "https://custom.llm.test/v1/chat/completions"
    );
  } finally {
    await proxy.close();
  }

  const safeCalls: UpstreamCall[] = [];
  const safeProxy = await startProxy(safeCalls, [], {
    allowUnsafeProviderURLs: false
  });
  try {
    const rejected = await postTurn(
      safeProxy.baseURL,
      {
        provider: "openai_compatible",
        model: "my-model",
        baseURL: "https://127.0.0.1/v1",
        currentDate: "2026-12-30",
        message: "你好"
      },
      "custom-user-key"
    );
    assert.equal(rejected.status, 400);
    assert.equal(safeCalls.length, 0);
  } finally {
    await safeProxy.close();
  }
});

test("image limits and missing API keys are rejected before provider access", async () => {
  const upstreamCalls: UpstreamCall[] = [];
  const proxy = await startProxy(upstreamCalls, []);
  try {
    const tooManyImages = await postTurn(
      proxy.baseURL,
      {
        provider: "openai",
        model: "gpt-test",
        currentDate: "2026-12-30",
        message: "看图片",
        images: Array.from({ length: 4 }, () => ({
          mediaType: "image/jpeg",
          dataBase64: TINY_JPEG_BASE64
        }))
      },
      "user-key"
    );
    assert.equal(tooManyImages.status, 400);

    const invalidType = await postTurn(
      proxy.baseURL,
      {
        provider: "openai",
        model: "gpt-test",
        currentDate: "2026-12-30",
        message: "看图片",
        images: [{ mediaType: "image/gif", dataBase64: TINY_JPEG_BASE64 }]
      },
      "user-key"
    );
    assert.equal(invalidType.status, 400);

    const missingKey = await postTurn(
      proxy.baseURL,
      {
        provider: "anthropic",
        model: "claude-test",
        currentDate: "2026-12-30",
        message: "你好"
      }
    );
    assert.equal(missingKey.status, 400);
    assert.match(await missingKey.text(), /API Key/);
    assert.equal(upstreamCalls.length, 0);
  } finally {
    await proxy.close();
  }
});

test("stateful provider conversations expire and never persist API keys", async () => {
  let now = 1_000;
  const store = new InMemoryConversationStore({
    ttlMs: 100,
    maxEntries: 2,
    now: () => now
  });
  const upstreamCalls: UpstreamCall[] = [];
  const proxy = await startProxy(
    upstreamCalls,
    [
      () =>
        jsonResponse({
          choices: [
            {
              message: {
                role: "assistant",
                content: null,
                tool_calls: [
                  {
                    id: "call_1",
                    type: "function",
                    function: {
                      name: "query_date_shift",
                      arguments: JSON.stringify({ date: "2026-12-30" })
                    }
                  }
                ]
              }
            }
          ]
        })
    ],
    { conversationStore: store }
  );
  try {
    const first = await postTurn(
      proxy.baseURL,
      {
        provider: "qwen",
        model: "qwen-test",
        currentDate: "2026-12-30",
        message: "查排班"
      },
      "ephemeral-secret-key"
    );
    assert.equal(first.status, 200);
    const payload = (await first.json()) as { responseId: string };
    assert.equal(store.size, 1);
    assert.equal(JSON.stringify(store.get(payload.responseId)).includes("ephemeral-secret-key"), false);

    now += 101;
    const expired = await postTurn(
      proxy.baseURL,
      {
        provider: "qwen",
        model: "qwen-test",
        previousResponseId: payload.responseId,
        currentDate: "2026-12-30",
        toolResults: [
          {
            callId: "call_1",
            output: JSON.stringify({ date: "2026-12-30", found: false })
          }
        ]
      },
      "ephemeral-secret-key"
    );
    assert.equal(expired.status, 409);
    assert.equal(store.size, 0);
  } finally {
    await proxy.close();
  }
});

test("tool policy separates read-only queries from confirmation-gated proposals", () => {
  assert.deepEqual(
    TOOL_POLICIES.map((policy) => policy.name),
    TOOL_DEFINITIONS.map((tool) => tool.name)
  );
  assert.equal(
    TOOL_POLICIES.filter((policy) => policy.access === "read_only").every(
      (policy) =>
        policy.access === "read_only" &&
        policy.confirmation === "not_required"
    ),
    true
  );
  const proposals = TOOL_POLICIES.filter(
    (policy) => policy.access === "proposal_only"
  );
  assert.equal(proposals.length, 3);
  assert.equal(
    proposals.every((policy) => policy.confirmation === "user_required"),
    true
  );
});

async function startProxy(
  upstreamCalls: UpstreamCall[],
  responders: Array<() => Response | Promise<Response>>,
  overrides: Partial<AgentServerOptions> = {}
): Promise<TestProxy> {
  const queue = [...responders];
  const fetchImpl: FetchLike = async (input, init) => {
    const url =
      typeof input === "string"
        ? input
        : input instanceof URL
          ? input.toString()
          : input.url;
    upstreamCalls.push({ url, init });
    const responder = queue.shift();
    if (!responder) {
      throw new Error("unexpected upstream call");
    }
    return responder();
  };
  const server = createAgentServer({
    proxyToken: PROXY_TOKEN,
    providerBaseURLs: { ...FIXED_TEST_BASE_URLS },
    allowUnsafeProviderURLs: true,
    fetchImpl,
    logger: silentLogger,
    ...overrides
  });
  await new Promise<void>((resolveListen, reject) => {
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => resolveListen());
  });
  const address = server.address();
  if (!address || typeof address === "string") {
    throw new Error("test_server_address_missing");
  }
  return {
    baseURL: `http://127.0.0.1:${address.port}`,
    upstreamCalls,
    close: () => closeServer(server)
  };
}

async function postTurn(
  baseURL: string,
  body: Record<string, unknown>,
  apiKey?: string
): Promise<Response> {
  const headers: Record<string, string> = {
    Authorization: `Bearer ${PROXY_TOKEN}`,
    "Content-Type": "application/json"
  };
  if (apiKey) {
    headers["X-Agent-API-Key"] = apiKey;
  }
  return fetch(`${baseURL}/v1/agent/turn`, {
    method: "POST",
    headers,
    body: JSON.stringify(body)
  });
}

function upstreamBody(call: UpstreamCall): Record<string, unknown> {
  const body = call.init?.body;
  assert.equal(typeof body, "string");
  if (typeof body !== "string") {
    throw new Error("upstream_body_missing");
  }
  return JSON.parse(body) as Record<string, unknown>;
}

function jsonResponse(payload: unknown): Response {
  return new Response(JSON.stringify(payload), {
    status: 200,
    headers: { "Content-Type": "application/json" }
  });
}

function openAITextResponse(id: string, text: string): unknown {
  return {
    id,
    status: "completed",
    output: [
      {
        type: "message",
        role: "assistant",
        content: [{ type: "output_text", text }]
      }
    ]
  };
}

async function closeServer(server: Server): Promise<void> {
  await new Promise<void>((resolveClose, reject) => {
    server.close((error) => {
      if (error) {
        reject(error);
      } else {
        resolveClose();
      }
    });
  });
}
