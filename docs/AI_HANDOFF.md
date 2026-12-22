# 给 Codex 与其他编程助手的交接

## 先确认工作目录与任务

仓库根目录有 `AGENTS.md`、`README.md`、`ios/`、`backend/`。不要使用维护者电脑的绝对路径。先读根目录规则、`docs/SETUP.md` 和 `CONTRIBUTING.md`，再查看 `git status`、分支及相关源码。

用户可能只希望构建安装，也可能提出功能修改。仅构建安装时不要重新生成项目、重写相机或改动 UI；遇到个人签名问题先排查 Team、Bundle Identifier、描述文件与设备支持。

## 已确定的产品范围

- iPhone 原生提词拍摄；SwiftUI / SwiftData / AVFoundation / AVKit / Photos。
- 各人本地保存台本，无账号注册、无云台本同步、无视频上传。
- AI 默认连共用后端；模型为服务器端配置，App 只持有内部访问码。不要增加服务地址/模型/密钥配置页面。
- 四种拍摄规格：1080p、4K，各 30/60 帧。前置自拍为主，后置按硬件提供倍率。录制期间锁定画质、倍率及镜头。
- 固定速度滚动、暂停、拖动、字号、速度、提词板高度/透明度。暂不做语音跟随、视频链接提取、美颜、剪辑或 HDR。
- UI 规则以 `AGENTS.md` 为准：白底蓝绿入口、紧凑列表、黑色拍摄页；只有内容、操作和必要状态，没有业务标语或实现解释。

## 代码入口与不变量

| 文件/模块 | 用途与边界 |
| --- | --- |
| `ios/App/Models.swift` | Script/ScriptDraft、ScrollClock、RecordingFlow、画质规格与降级顺序 |
| `LibraryViews.swift` | 台本列表和编辑，退出未保存草稿需确认 |
| `WritingView.swift` / `WritingService.swift` | AI 生成与润色；取消/失败保留原稿，候选结果确认后才能写入 |
| `Settings.swift` | 读取安装包私有服务配置，访问码进入 Keychain；普通偏好 UserDefaults |
| `CameraService.swift` | 相机会话、格式和倍率修改全部在 captureQueue；优先系统虚拟多镜头 |
| `CameraConfiguration.swift` | 硬件倍率与显示倍率换算、范围约束；不得把超广角 0.5×误写成1× |
| `RecordingViewModel.swift` | 权限、倒计时、录制事件、生命周期；UI 更新在 MainActor |
| `RecordingView.swift` / `Teleprompter.swift` | 提词独立叠加，不写入视频；CADisplayLink 使用经过时间推进 |
| `RecordingStore.swift` / `VideoReviewView.swift` | 等文件完成后才预览；相册失败仍保留视频；恢复未保存录像 |
| `backend/app/config.py` | 读取服务器环境变量；公开示例不可作为实际凭据 |
| `backend/app/writing.py` | MiMo Chat Completions，api-key 头、关闭思考，仅完整 assistant 正文算成功 |
| `backend/app/main.py` | 鉴权、每码10次/分钟、全局2并发、120秒期限、取消及脱敏日志 |

相机 `didStartRecording` 后再滚动；`didFinishRecording` 后才能打开成片。前置预览镜像但录像不镜像，固定竖屏、SDR。变焦按钮表示视角倍率，系统可因光线/对焦改用其他物理镜头。不要宣称全部倍率都是无损光学变焦。

## 构建与测试

先运行：

```sh
xcodebuild -version
xcrun simctl list devices available
xcrun xctrace list devices
```

用实际可用目的地替换示例。最低 iOS 17 不代表任意旧版 Xcode 都能编译，优先使用验证过的工具链或更新的兼容版本。

```sh
xcodebuild -project ios/Teleprompter.xcodeproj -scheme Teleprompter \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -parallel-testing-enabled NO -only-testing:TeleprompterTests test

xcodebuild -project ios/Teleprompter.xcodeproj -scheme Teleprompter \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -parallel-testing-enabled NO -only-testing:TeleprompterUITests test

docker build --target test -t teleprompter-backend:test backend
docker run --rm teleprompter-backend:test
```

真机需自己的签名，手机解锁、连接并授予权限。`CameraHardwareTests/testFourModesAndZoomOnIPhone15ProMax` 专门验证 iPhone 15 Pro Max 的四规格和0.5/1/2/5倍率，不能把其断言直接套到别的机型。它启动相机预览但不录制；其他机型需以其能力调整验收预期，不伪造支持。

真实安装包配置测试在未提供团队配置时跳过，真机相机测试在模拟器上跳过，报告中必须标明。通常不必重复运行与变更无关的测试，但相机配置修改必须明确哪些真机检查完成、哪些仍未做。

## 凭据与权限

- 本地 `ios/App/ServiceConfiguration.private.json` 由维护者私下提供，不能提交或在输出中展示其内容。
- 后端模型密钥、SSH 私钥和服务器登录信息不随源码分发。用户提出共同开发不自动授权生产部署、账号登录或权限变更。
- GitHub 公开仓库可匿名 clone。不能让用户把登录密码或 token 粘贴到聊天；不能为推送擅自更改用户登录状态。
- 常规测试不访问生产模型，不请求同事提供服务器私钥。API 契约已足够独立开发客户端。

## 可直接交给 AI 的开场指令

```text
请先阅读 AGENTS.md、docs/SETUP.md、docs/AI_HANDOFF.md 和 CONTRIBUTING.md。
目标是在我的 Mac 上构建该项目并安装到我的 iPhone，或完成我随后指定的功能。
先检查工具链、设备、分支和本地改动。使用我自己的 Apple 签名，保留我的安装标识；
不要把个人签名改动或 ServiceConfiguration.private.json 提交到仓库。
AI 使用维护者提供的共用后端配置，不要新增用户服务设置页或修改生产服务器。
需要登录、验证码、设备解锁或团队选择时告诉我具体步骤，不要自行登录或切换账号。
功能修改先明确验收条件，完成后报告改动、测试和未验证事项。
```
