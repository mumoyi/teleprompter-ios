# 提词拍摄

原生 iPhone 提词器：本地台本、AI 起稿与润色、固定速度提词、相机有声录制、视频预览和保存相册。SwiftUI + SwiftData + AVFoundation；AI 后端使用 FastAPI + MiMo。台本默认在手机保存，视频不上传后端。

## 从这里开始

- **自己构建安装**：[完整安装与续签步骤](docs/SETUP.md)
- **让 Codex 接手**：[AI 开发交接](docs/AI_HANDOFF.md) 和 [AGENTS.md](AGENTS.md)
- **共同开发**：[分支、提交、合并和无账号协作](CONTRIBUTING.md)
- **验证状态**：[已经验证和仍待验收的项目](docs/VALIDATION.md)
- **后端维护**：[部署说明](deploy/README.md)

仓库公开，下载或 `git clone` 不需要 GitHub 账号。提交 Pull Request 需要账号；没有账号的同事可提交 Git 补丁，由维护者合并。

```sh
git clone https://github.com/mumoyi/teleprompter-ios.git
cd teleprompter-ios
open ios/Teleprompter.xcodeproj
```

需要 Mac、Xcode 和 iOS 17+ 的 iPhone。当前验证工具链为 Xcode 27.3；工程使用 Xcode 16 引入的同步文件组，必须使用能支持自己手机系统的 Xcode。模拟器可验证页面和台本，不能验收真实相机。免费 Apple 账号通常每 7 天需要重新签名并覆盖安装。

## AI 配置

团队成员共用维护者现有后端，无需部署服务器。由维护者单独提供 `ServiceConfiguration.private.json`，放到 `ios/App/` 后构建，App 自动加载配置，不向使用者显示地址、密钥或模型设置入口。该文件被 Git 忽略，**不要上传公有仓库**。

公开源码不含实际访问码。没有这份配置也可构建，使用本地台本、提词和拍摄；AI 请求不会获得授权。示例为 `ios/ServiceConfiguration.example.json`。模型密钥只在服务器；App 内部访问码可由安装包提取，并不等于模型密钥。共用访问码同时共用限流和撤销范围。

## 拍摄功能

- 前置自拍、固定竖屏，也可切后置。
- 1080p / 30、60 帧，4K / 30、60 帧；只提供当前相机支持的选项，必要时明确降级。默认 4K / 30 帧。
- iPhone 15 Pro Max 后置倍率：0.5×、1×、2×、5×。其他设备按能力显示，系统决定实际使用的物理镜头。
- 拍摄设置支持滑动变焦，在设备允许范围内后置最高 15×、前置最高 3×。2×和中间倍率可能涉及裁切。
- 3 秒倒计时；实际开录后开始提词。可暂停、拖动、调速和隐藏台词，文字及控件不进入成片。
- 倒计时、录像和结束写入期间锁定画质、倍率和镜头切换。
- 前置预览镜像，视频不镜像；SDR，优先 HEVC / MOV，支持时启用标准防抖。
- 成片先在 App 内保存，成功导入相册或确认删除后清理。未保存录像可在下次打开时恢复预览；卸载 App 会删除本地数据。

## 架构

```text
ios/App/       SwiftUI 页面、业务状态、台本、相机和本地录像
ios/Tests/     数据、状态机、变焦、网络及真机配置测试
ios/UITests/   页面操作测试
backend/app/   HTTP 接口、鉴权、限流、MiMo 文案客户端
backend/tests/ 模拟上游的接口测试
deploy/        Docker Compose 与配置模板
docs/          安装、AI 交接、界面和验收说明
```

View 显示内容，ViewModel 协调流程，Service 执行相机或网络操作。所有相机会话修改在串行队列；停止录制后等待文件结束回调，再打开预览。台本使用 SwiftData，AI 候选稿需确认后才进入编辑草稿。

手机只向后端发送主动提交的主题或原稿，不上传视频。后端不保存台本、视频或模型请求正文。单 worker 提供每访问码每分钟 10 次、全局最多 2 个模型请求；总期限 120 秒，不自动重试。

## API 与测试

| 接口 | 用途 |
| --- | --- |
| `GET /healthz` | 存活检查，不调用模型 |
| `GET /api/v1/status` | Bearer 访问码鉴权检查 |
| `POST /api/v1/writing` | 生成和润色 |

```json
{"operation":"generate","input":"介绍周末散步的好处","duration_seconds":60,"tone":"natural"}
```

`operation` 为 `generate/rewrite`；输入去除空白后 1～10000 字符；时长为 30/60/120/180/300 秒；风格为 `natural/professional/lively`。成功返回 `{"text":"正文"}`；错误为 401/422/429/502/504。团队入口带 `/teleprompter` 前缀。

```sh
# 不访问真实 AI 服务
docker build --target test -t teleprompter-backend:test backend
docker run --rm teleprompter-backend:test

# 先查询本机模拟器名称，再替换下方名称
xcrun simctl list devices available
xcodebuild -project ios/Teleprompter.xcodeproj -scheme Teleprompter \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -parallel-testing-enabled NO -only-testing:TeleprompterTests test
```

没有团队配置时，真实安装包配置测试会跳过；模拟器上的真机相机测试也会跳过。不得将跳过、构建通过或模拟器画面当成真机录像验收。完整约束见 `AGENTS.md`。
