# 钉钉排班网关

`dingtalk-shift-gateway.mjs` 是一个无第三方依赖的 Node.js 18+ 网关，用来把钉钉考勤排班转换为钉历使用的标准 JSON。

## 为什么需要网关

- 钉钉排班接口只支持企业内部应用或第三方企业应用，当前实际要求 `qyapi_attendance_group_manage`；建议同时开通 `qyapi_attendance_group_read` 和 `qyapi_base`。
- AppKey / AppSecret 不能安全地放进 IPA。
- 企业 `access_token` 通常约 2 小时过期，网关可自动缓存并刷新。

## 启动

```bash
export DINGTALK_APP_KEY="你的企业内部应用 AppKey"
export DINGTALK_APP_SECRET="你的企业内部应用 AppSecret"
export DINGTALK_OPERATOR_USER_ID="有考勤查询权限的操作人 userId"
export GATEWAY_TOKEN="自定义一个较长的随机串"
export PORT=8787
node dingtalk-shift-gateway.mjs
```

生产环境请放在 HTTPS 反向代理后，例如 `https://calendar.example.com/shifts`。App 只保存 `GATEWAY_TOKEN`，不接触 AppSecret 或企业 access token。

## 接口

```http
POST /shifts
Authorization: Bearer <GATEWAY_TOKEN>
Content-Type: application/json

{
  "userId": "员工 userId",
  "operatorUserId": "操作人 userId",
  "from": 1798387200000,
  "to": 1803638400000
}
```

响应：

```json
{
  "shifts": [
    {
      "id": "user123-2026-12-29-677995086",
      "date": "2026-12-29",
      "name": "夜班",
      "isRest": false,
      "workMinutes": 540,
      "segments": [
        {
          "start": "19:00",
          "end": "05:00",
          "startDayOffset": 0,
          "endDayOffset": 1
        }
      ],
      "rests": []
    }
  ]
}
```

## 钉钉侧准备

1. 企业管理员登录钉钉开放平台，创建「企业内部应用」。
2. 在权限管理中申请 `qyapi_attendance_group_manage`，并建议同时申请 `qyapi_attendance_group_read`、`qyapi_base`。
3. 等待管理员批准权限，然后发布或启用应用新版本。
4. 重新获取 AppKey、AppSecret 对应的企业 `access_token`；旧 token 可能尚未包含新权限。
5. 确定员工 `userId` 与有考勤权限的操作人 userId。

网关调用：

- `POST /topapi/attendance/schedule/shift/listbydays`
- `POST /topapi/attendance/shift/query`
- `GET /gettoken`

应用内选择「HTTPS 网关」，填写网关 URL、Bearer Token、员工 userId 和操作人 userId 即可。
