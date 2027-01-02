# DingLi Agent Proxy

钉历 Agent 的服务端代理。它负责适配多个模型服务商、固定系统提示与只读工具清单，并协调 OpenAI Responses API、Anthropic Messages API 和 OpenAI 兼容 Chat Completions API。

日历和排班数据不会上传到这个 Node.js 服务。App 在本地执行查询工具，只把当前问题所需的最小结果作为工具输出回传。钉历默认使用 iOS 端的 API Key 直连模式，不经过本代理；只有用户主动选择“自建服务器代理”时才需要部署此服务。代理模式使用服务端环境变量中的模型密钥，iOS 不会上传个人 API Key。

## 支持的模型服务

| Provider ID | 服务商 | 接口 |
| --- | --- | --- |
| `openai` | OpenAI | Responses API |
| `anthropic` | Anthropic | Messages API |
| `qwen` | 通义千问 / DashScope | OpenAI 兼容 Chat Completions |
| `deepseek` | DeepSeek | OpenAI 兼容 Chat Completions |
| `openai_compatible` | 任意兼容服务 | 用户提供的 HTTPS Chat Completions 地址 |

所有适配器都支持文本、工具调用结果归一化和只读工具白名单。OpenAI、Anthropic、通义千问及兼容接口支持图片数据；DeepSeek 官方文本接口不支持图片输入，选择 `deepseek` 时会在代理入口直接拒绝图片。需要接入支持视觉的第三方兼容模型时，请使用 `openai_compatible`。

## 配置

```bash
cd AgentBackend
npm install
cp .env.example .env
```

编辑 `.env`：

- `OPENAI_MODEL`：OpenAI 默认模型。用户也可在 App 内覆盖模型名称。
- `AGENT_PROXY_TOKEN`：App 访问代理使用的 Bearer Token，至少 16 个字符。建议用 `openssl rand -hex 32` 生成。
- `PORT`：默认 `8788`，与现有钉钉排班网关 `8787` 分开。
- `HOST`：默认 `127.0.0.1`。若前面有 HTTPS 反向代理，保持本机监听即可。
- `OPENAI_API_KEY`、`ANTHROPIC_API_KEY`、`QWEN_API_KEY`、`DEEPSEEK_API_KEY`、`OPENAI_COMPATIBLE_API_KEY`：代理模式使用的服务端模型密钥。
- `OPENAI_BASE_URL`：可选，仅覆盖 OpenAI 默认接口地址，主要用于测试或兼容代理。

当前 iOS 的代理模式不会发送 `X-Agent-API-Key`。代理接口仍保留该可选请求头，用于兼容旧客户端或自建客户端；该值只存在于当前进程内存中，不进入会话存储、响应、错误消息或日志。

## 运行与测试

```bash
npm test
npm run typecheck
npm start
```

健康检查：

```bash
curl http://127.0.0.1:8788/healthz
```

iPhone 不能直接访问电脑的 `localhost`。只有选择代理模式时才需要把这个服务部署到有 HTTPS 的服务器，并在钉历的 Agent 设置里填写代理基础地址与同一个 `AGENT_PROXY_TOKEN`，例如：

```text
https://agent.example.com
```

App 会请求 `https://agent.example.com/v1/agent/turn`。模拟器本机调试可使用 `http://127.0.0.1:8788`。

## 请求格式

`POST /v1/agent/turn`：

```text
Authorization: Bearer <AGENT_PROXY_TOKEN>
X-Agent-API-Key: <可选、兼容旧客户端；当前 iOS 代理模式不发送>
Content-Type: application/json
```

首轮文本或图片请求：

```json
{
  "previousResponseId": null,
  "currentDate": "2026-12-30",
  "provider": "openai",
  "model": "gpt-4.1-mini",
  "message": "这张排班截图和日历一致吗？",
  "images": [
    {
      "mediaType": "image/jpeg",
      "dataBase64": "/9j/..."
    }
  ]
}
```

自定义 OpenAI 兼容服务还需提供 `baseURL`：

```json
{
  "provider": "openai_compatible",
  "model": "your-vision-model",
  "baseURL": "https://your-provider.example/v1"
}
```

模型返回工具调用后，App 本地执行并回传：

```json
{
  "previousResponseId": "resp_... 或 conv_...",
  "currentDate": "2026-12-30",
  "provider": "openai",
  "model": "gpt-4.1-mini",
  "toolResults": [
    {
      "callId": "call_...",
      "output": "{\"date\":\"2026-12-30\",\"events\":[]}"
    }
  ]
}
```

代理响应：

```json
{
  "responseId": "resp_... 或 conv_...",
  "message": null,
  "toolCalls": [
    {
      "callId": "call_...",
      "name": "query_date_events",
      "arguments": "{\"date\":\"2026-12-30\"}"
    }
  ]
}
```

## 图片限制

- 每次最多 3 张图片；
- 单张解码后不超过 2 MB；
- 单次请求图片总量不超过 5 MB；
- 仅接受 `image/jpeg`、`image/png`、`image/webp`；
- iOS 端会先缩放并重新编码为 JPEG，移除原始元数据。

图片仅在用户附图和开启云端授权后发送。OpenAI 适配器使用 `input_image`，Anthropic 使用 base64 image block，兼容 Chat Completions 服务使用 `image_url` data URL。

DeepSeek 显式 Provider 默认使用 `https://api.deepseek.com/v1` 和 `deepseek-chat`，只接受文本、日程工具结果与排班工具结果，不接受图片字段。

## 会话与安全

- OpenAI 使用 Responses API 的 `previous_response_id`。
- Anthropic、DeepSeek 与 OpenAI 兼容接口使用代理内存中的短期会话状态，返回不透明 `conv_...` 标识；会话有效期约 20 分钟，最多保留 8 个，不持久化。
- 会话记录只保存模型消息与工具调用状态，以及不可逆的 API Key 指纹，不保存 API Key 明文。
- 上下文过期或切换服务商/API Key 后的续链请求会返回 HTTP `409`，App 会提示开启新对话。
- 自定义兼容地址必须是 HTTPS 公网地址；代理会拒绝 localhost、内网和链路本地地址，并禁止自动跟随重定向。
- 客户端只能提交 `previousResponseId`、`currentDate`、`provider`、`model`、`baseURL`、`message`、`images`、`toolResults`。系统提示、工具清单和只读策略仍由服务端固定。

## 只读工具

允许的工具只有：

- `query_date_events`
- `query_date_shift`
- `query_upcoming_week`
- `query_next_rest_day`
- `generate_weekly_summary`

工具策略在代码中显式标记为 `access: "read_only"`。Provider 网关、会话存储和工具策略均独立于聊天 HTTP 层，后续主动提醒或后台任务可以复用同一条模型调用链，但本阶段不注册任何通知、写入或自主同步工具。

代理不会接收完整日历快照。工具结果不包含备注、参会人、组织者、会议链接、内部 ID、日历名称或同步元数据。所有 Agent 网络错误只显示在对话页，不影响 App 原有日历、排班、OCR、小组件与同步逻辑。
