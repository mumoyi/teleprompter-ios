# 共同开发

这是同事共同维护的公有源码仓库。下载不需要账号；通过 GitHub 提交 PR 需要自己的 GitHub 账号。不要共享维护者账号、服务器账号或私钥。

## 分支与提交

- `main` 保存已核对的版本；每项改动使用 `feat/简短名称`、`fix/简短名称` 或 `docs/简短名称` 分支。
- 开工先读 `AGENTS.md` 和 `docs/AI_HANDOFF.md`，检查 `git status`。有别人的未提交改动时不要覆盖或清理。
- 一个提交围绕一个问题；提交前运行与修改有关的测试，并写明没有验证的部分。
- 不提交团队配置、`.env`、证书、私钥、真实台本/视频、构建产物或自己的签名字段。不要把账号、访问码放进 PR 正文、截图或报错日志。

有仓库写权限：

```sh
git switch main
git pull --ff-only
git switch -c feat/your-feature
# 修改并测试
git diff
# 只暂存确认属于本次改动的文件/片段，不盲目 git add .
git add -p
git diff --cached
git commit -m "说明具体改动"
git push -u origin feat/your-feature
```

然后在 GitHub 发起合并到 `main` 的 Pull Request。公开不等于任何人有写权限；尚无写权限的成员可以 Fork，再从自己的 Fork 发起 PR，或由维护者邀请成为协作者。邀请需要成员账号，本次交付不自动邀请任何人。

合并前说明：问题及变化、测试结果、真机是否验证、对接口/数据/签名的影响。由维护者审阅后合并。不要为了省事直接 force-push `main`。

## 没有 GitHub 账号也可协作

可以匿名 clone，照常在本地分支开发和提交，然后导出补丁交给维护者：

```sh
# 在功能分支，且业务改动已提交；先检查补丁不包含配置或个人签名
git format-patch origin/main --stdout > ../teleprompter-feature.patch
```

维护者在独立分支审阅后使用 `git am` 导入并测试。需要停止有冲突的导入可使用 `git am --abort`，不要丢弃工作区其他改动。补丁仍包含提交作者信息，提交前可自行配置适合公开使用的 Git 姓名和邮箱。

仅下载 ZIP 的同事也可修改，但没有基线历史，合并容易遗漏；建议协助其改为 Git clone，再提交补丁。

## 个人签名与同步

Xcode 中选择自己的 Team/Bundle Identifier 通常会修改 `ios/Teleprompter.xcodeproj/project.pbxproj`。它们只属于自己的安装，不要提交回公共工程。

- 若本次改动不涉及工程结构，不暂存 `project.pbxproj`。
- 若需要修改测试目标或工程设置，用 `git add -p` 只选功能相关片段；个人签名仍留本地。
- 更新前可将个人签名差异保存到仓库外的补丁，核对仅含签名后再恢复该文件的公共版本、同步代码，最后重新应用个人配置。不要把包含其他工程改动的整个文件直接还原。
- 再次覆盖安装时保持本人 Team 和 Bundle Identifier，避免产生第二份 App 或丢失数据。

## 后端协作

源码可共同改，但现有线上服务由维护者部署。前端开发不需要服务器访问权限。后端修改使用本地模拟测试，不能在普通测试中调用生产 AI、消耗额度或修改共用访问码。

若要改手机 API，先明确兼容策略。已经安装的旧 App 会继续使用现有接口，不能只更新服务器就破坏旧版本。部署、密钥轮换、生产访问和数据操作由维护者单独安排。
