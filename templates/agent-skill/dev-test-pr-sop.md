# Agent 开发 → 隔离测试 → 结构化汇报提 PR 标准 SOP

> 将本模板放入个人项目的 `AGENTS.md`（或对应 Harness 的 Skills 目录），即可在 **Antigravity、Codex、Claude Code、OpenCode** 之间通用。

## 1. 安全边界（硬规则）
- **严禁直接提交或强推 `main` 分支**；所有改动必须在独立特性分支（如 `agent/<short-topic>`）上完成。
- **严禁修改 `.github/workflows/` 下的 CI/CD 流水线文件**，除非任务明确要求并在 PR 中单独高亮说明。
- **严禁输出或提交任何密钥、Token、`.env` 正式配置**；禁止访问任何正式生产机或生产数据库。

## 2. 开发与隔离自测流程
1. **需求对齐与最小改动**：先阅读相关代码与现有测试，给出简短实现方案后再修改。
2. **代码质量闸门**：修改完成后必须依次运行并确保通过：
   - 类型检查 / Lint（如 `pnpm typecheck` / `pnpm lint` / `pytest` / `go vet`）
   - 单元测试与构建（如 `pnpm test` / `pnpm build`）
3. **容器化/运行冒烟验证（如项目含 Dockerfile）**：
   - 在开发机本地用隔离项目名构建并启动临时容器，验证 `/health` 接口与核心路径；
   - 验证完毕后务必清理临时测试容器（仅清理本次临时 project，严禁执行全局 `docker system prune`）。

## 3. 提交 PR 与结构化反馈模板
所有检查通过后，推送特性分支并创建 GitHub PR（如未授权自动创建 PR，则把完整汇报输出给用户确认）。PR 描述与返回给用户的最终汇报必须严格包含以下 5 项：

```markdown
### 1. 变更摘要
- 本次改动解决了什么问题（2~4 条要点）

### 2. 关键文件变动
- `path/to/file` — 简述改动原因

### 3. 测试与验证结果
- [x] Lint / Typecheck：通过（附命令）
- [x] 单元测试：通过（X passed, 0 failed）
- [x] 构建 / 临时容器冒烟：通过

### 4. 风险与上线注意事项
- 是否涉及数据库 Schema 迁移 / 破坏性 API 变更 / 新增环境变量（若无则写“无”）

### 5. PR 链接与下一步
- PR: <GitHub PR URL>
- 待人工 Review 并 Merge 到 `main` 后，将由 GitHub Actions 自动构建并滚动部署至本地正式 Docker。
```
