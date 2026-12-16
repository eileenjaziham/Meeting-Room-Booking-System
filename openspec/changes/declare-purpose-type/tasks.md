# Tasks
## 1. 后端
- [x] 1.1 迁移 `2026-12-17-purpose-type.sql` + `mysql-init.sql`：`declared_type`、`spot_check` 两列；MySQL 8.0.44 实跑，重复执行幂等。
- [x] 1.2 同上已实现；单测 `declaredPurposeTypeRouting` 覆盖声明/不一致/other/旧规则四组，7 项单测全过。
- [x] 1.3 已实现；补充理由时清空 declaredType 并走关键词兜底。
- [x] 1.4 集成 9/9 通过：声明+“班会”→auto 10 无抽查；声明+乱写→auto 10 且 spot_check=1+审计；other→manual_pending；不传→旧规则不变；批次正常分配并展示密码。

## 2. 小程序
- [x] 2.1 已实现（utils/purpose-type.js 纯函数 + 页面单选芯片/模板/提示）。
- [x] 2.2 管理详情增抽查提示；tests/purpose-type.test.js 2 项通过；npm run check 结构检查通过（WCC 编译仍受 arm64 沙箱限制）。
- [x] 2.3 api.md 已更新；openspec validate --all --strict 通过。

## 3. 验收
- [x] 3.1 对照 spec 四条 Requirement 核对证据齐全；无阻塞缺口。
## Workflow follow-up
- 小程序端选项与模板在微信开发者工具中的实际渲染待真机/模拟器确认；其余同 auto-review-and-conflict-allocation 的 follow-up。
