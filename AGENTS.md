# AGENTS.md

- 远端：`github` 为 iOS 开发/发布，`origin` 为 RN 上游。新任务从 `github/main` 建分支；提交/合并/推送须用户授权，默认不建 PR。
- 提交格式：Conventional Commits `<type>[(scope)][!]: <中文描述>`。
- 校验命令：`python3 scripts/lint-no-comments.py`、`python3 scripts/lint-repo-rules.py`、`python3 scripts/sync-fixtures.py`、`bash scripts/build.sh`、`bash scripts/test.sh [PackageName]`。
- 构建与测试：工程配置改 `project.yml`；`xcodebuild` 用 `-jobs 2`（高负载 `-jobs 1`），测试加 `-parallel-testing-enabled NO` 且一次只用一台模拟器，结束后关闭本任务启动的模拟器。
- 严禁提交真实账号、令牌或原始响应。
