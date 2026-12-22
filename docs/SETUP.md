# 从源码安装到自己的 iPhone

本指南适用于本人和协助本人的 Codex。只安装和修改 iOS App 不需要服务器、服务器私钥、Python 或 Docker。不要将维护者的 Apple 签名身份复制给同事。

## 1. 准备设备与工具

1. 准备自己的 Mac、iPhone、可传数据的数据线和 Apple 账号；免费账号可以开发自用。
2. 从 Mac App Store 或 Apple 开发者官网下载 Xcode，首次打开完成组件安装；按需要安装 iOS 平台支持和一个模拟器。
3. 在 Xcode → Settings → Accounts（有些版本叫 Apple Accounts）添加自己的 Apple 账号。登录、验证码和协议由本人处理，不把密码交给 AI。
4. 在 Xcode → Settings → Locations 确认 Command Line Tools 选择了当前 Xcode。可在终端运行 `xcodebuild -version` 检查。
5. iPhone 最低 iOS 17。Xcode 还必须支持手机当前系统；若设备显示 Incompatible，应先检查 Xcode 和平台支持版本，不是把 App 最低版本提高到手机版本。

## 2. 下载源码

建议 Git，后续更新方便；下载公开源码不需要 GitHub 登录。

```sh
mkdir -p ~/Developer
cd ~/Developer
git clone https://github.com/mumoyi/teleprompter-ios.git
cd teleprompter-ios
```

没有 Git 习惯，也可打开仓库 → Code → Download ZIP，再解压到固定工作目录。ZIP 没有 Git 历史，长期共同开发建议换用 clone。

将 Codex 的工作目录设置为该项目根目录，让它先读 `AGENTS.md`、`docs/AI_HANDOFF.md` 和本文件。不要让它猜测另一台电脑的绝对路径。

## 3. 放入团队 AI 配置

1. 向维护者取得单独发送的 `ServiceConfiguration.private.json`（或解压团队配置包）。
2. 将其复制到 `ios/App/ServiceConfiguration.private.json`。文件名必须完全一致，不能带 `(1)` 或 `.txt` 后缀。
3. 在项目根目录运行：

```sh
chmod 600 ios/App/ServiceConfiguration.private.json
git check-ignore ios/App/ServiceConfiguration.private.json
```

最后一条应输出该路径，表示不会被普通 `git add` 提交。**不要使用 `git add -f` 提交它，也不要在对话或日志输出访问码。**

文件包含现有后端地址和共用访问码，不含模型密钥。App 构建时自动打包并写入 Keychain，手机使用者无需配置服务。不拿到配置也可先用本地功能；AI 无法使用属于预期，不应删除后端鉴权来解决。

仅查看示例或进行独立后端开发时可参考 `ios/ServiceConfiguration.example.json`，不要把占位访问码当作可用配置。

## 4. 设置自己的签名

```sh
open ios/Teleprompter.xcodeproj
```

1. 点击 Xcode 左侧最上方蓝色工程图标，在 TARGETS 中选择 **Teleprompter**，不要误选 PROJECT。
2. 打开 **Signing & Capabilities**，勾选 **Automatically manage signing**。
3. **Team** 选择自己 Apple 账号的 Personal Team，或自己有权限的付费团队。
4. **Bundle Identifier** 改为个人唯一标识，例如 `com.yourname.teleprompter`。`yourname` 换成你自己的英文名或独特后缀，不要原样照抄 `com.example.teleprompter`。
5. 确保 Debug、Release 使用同一身份。只运行 App 不需要配置测试目标；需要运行测试时，也为 **TeleprompterTests** 和 **TeleprompterUITests** 选择自己的 Team，并将 Bundle Identifier 分别设为 App 标识加 `.TeleprompterTests`、`.TeleprompterUITests`。
6. 等待 Xcode 自动准备开发证书和描述文件。若提示标识不可用，换一个唯一标识；若提示没有描述文件，检查 Team、网络、设备是否连接以及自动签名是否开启。

公开工程的 Team 刻意留空。个人签名选择可能修改 `project.pbxproj`；这些本机字段不应进入公共合并，功能改动提交时只选择相关差异，见协作指南。后续更新不要随意改变自己的 Bundle Identifier，否则手机会把它当成另一个 App。

## 5. 连接并安装

1. 数据线连接 iPhone，解锁；手机出现“信任此电脑”时确认，按要求输入手机密码。
2. 在 Xcode → Window → Devices and Simulators 中确认设备出现。等待配对和开发支持准备完成。
3. 在手机 **设置 → 隐私与安全性 → 开发者模式** 开启，按提示重启并再次确认。首次连接后该入口才可能出现。
4. Xcode 顶部选择 **Teleprompter** scheme；运行设备选择自己的真实 iPhone，而不是模拟器、Any iOS Device 或测试目标。
5. 按 **⌘R**。构建、签名并安装完成前保持手机解锁和连接。
6. 若手机提示不受信任的开发者，在 **设置 → 通用 → VPN 与设备管理 → 开发者 App** 中信任自己的开发者身份，然后重新打开 App。设置名称可能随 iOS 版本变化。
7. 第一次进入拍摄允许相机和麦克风；保存视频时再允许添加到相册。

无线安装可在已配对设备的 Xcode 设备窗口启用网络连接。需要手机可达且通常在同一局域网，不保证跨互联网远程续签。

## 6. 首次验收

- 新建、保存台本，退出后重新打开确认仍在。
- 打开智能文案生成短稿，确认后保存；不要只用后端健康检查判断 AI 可用。
- 打开拍摄，选择当前支持的画质，检查前后镜头、倍率和提词滚动。
- 录制短片，停止后等待预览；听声音、看方向和视频规格，确认没有把提词板录进成片，再保存到相册。
- 本机可能不支持全部镜头或 4K / 60 帧，以拍摄页实际选项为准。模拟器没有真实相机不能代替此步骤。

## 7. 免费签名到期与更新

免费 Personal Team 的开发签名通常有效 7 天，以 Xcode 生成的描述文件为准。即使是自己写的软件，长期使用也需定期重新签名安装。

1. 到期前或到期后，重新连接并解锁同一台手机。
2. 打开原项目，保持同一 Team 和 Bundle Identifier，按 **⌘R** 覆盖安装。
3. 无须为了续签修改代码。仅在 Mac 重签不会延长手机里旧安装包的有效期，必须将新签名版本安装到手机。
4. **不要先卸载 App**，否则本地台本和未导出录像会丢失。保持身份直接覆盖安装通常保留数据；重要录像应先导出相册。
5. 签名到期不代表源码失效，也与共享 AI 后端无关；更新后端模型不需要重装 App。

更新代码前，先检查 `git status` 并提交业务改动到自己的分支，另存个人签名差异。按 `CONTRIBUTING.md` 同步，不用 `reset --hard` 或覆盖整个目录清理本机改动。

## 常见问题

| 现象 | 检查 |
| --- | --- |
| 没有可选手机 / Incompatible | 数据线、信任、开发者模式、Xcode 对当前 iOS 的支持 |
| No profiles were found | 自己的 Team、唯一 Bundle Identifier、自动签名、网络、已连接设备 |
| App 已安装但不能启动 | 手机是否解锁、开发者身份是否信任、描述文件是否过期 |
| AI 不可用 | 私有配置是否放入正确位置并重新构建、访问码是否有效、网络与后端；不要打印配置内容 |
| 相机黑屏或权限拒绝 | 用真实 iPhone，在系统设置中允许相机和麦克风 |
| 无法选择某个画质/倍率 | 当前设备和镜头能力限制，不能只修改界面强行开启 |
| 视频不在相册 | 是否在预览页点保存并授权；未保存的录像仍在 App 内 |
| 多位同事请求返回 429 | 共用访问码共用每分钟额度，后端还有全局并发限制，稍后手动重试 |
