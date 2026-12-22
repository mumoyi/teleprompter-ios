# 后端部署与维护

普通同事构建 iOS 时不需要部署后端。团队 App 使用维护者现有 HTTPS 服务，私有配置由维护者单独提供。本文件只用于后端开发和在自己有权限的环境部署，不包含生产服务器地址、登录凭据或密钥。

## 环境

Python 3.12 / FastAPI / httpx / Uvicorn，Docker Compose，已有 HTTPS 反向代理。无数据库、无台本同步、无视频存储。保持单 worker、单实例，进程内限流不支持直接水平扩容。

```sh
cp deploy/.env.example deploy/.env
chmod 600 deploy/.env
# 本人在本地编辑 .env，填入合法模型密钥和内部访问码
cd deploy
docker compose -p teleprompter up -d --build
```

`APP_ACCESS_TOKENS` 是名字到随机访问码的 JSON 对象，每个码至少 24 字符且唯一。团队当前选择共用一套访问配置；共用访问码会共用每分钟额度，撤销会影响所有持有该码的安装包。

`AI_BASE_URL`、`AI_MODEL`、`AI_API_KEY` 只在服务器使用。当前客户端适配 MiMo `/chat/completions`，使用 `api-key` 请求头和 `thinking: {"type":"disabled"}`，只接受 `finish_reason=stop` 的非空 assistant 正文。示例模型为 `mimo-v2.6-flash`；实际可用性和费用以模型服务为准。

Compose 仅发布 `127.0.0.1:8000`。例如在有权维护的 Caddy 站点中增加：

```caddyfile
handle_path /teleprompter/* {
    request_body {
        max_size 128KB
    }
    reverse_proxy 127.0.0.1:8000
}
```

先备份、验证代理配置，再加载；不要覆盖站点其他路由。若代理也在容器中，应使用私有 Docker 网络访问，不公开 8000 端口。App 使用 HTTPS，不关闭证书校验。

## 验证和更新

1. `/teleprompter/healthz` 返回 200，仅证明服务存活。
2. `/teleprompter/api/v1/status` 无访问码返回 401，有效 Bearer 访问码返回 200。
3. 在明确同意真实调用和费用的情况下，生成一次文案，返回非空 `text` 才证明 AI 接通。

```sh
cd deploy
docker compose -p teleprompter ps
docker compose -p teleprompter logs --tail 100 api
# 代码更新
docker compose -p teleprompter up -d --build api
# 仅更新环境变量
docker compose -p teleprompter up -d --force-recreate api
```

日志只记录请求编号、状态和耗时，不记录台本、访问码或模型响应。模型错误统一转换为 502，超时 504，限流 429；不自动重试。

更新前备份当前源码、环境配置和镜像。只操作本项目服务，不清理整台服务器的容器、卷或镜像。更换上游协议需更新后端适配层并测试，不能只换 URL；保持 App API 和入口兼容时，无需同事重新配置或安装。
