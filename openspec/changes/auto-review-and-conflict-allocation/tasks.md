# Tasks
## 1. 数据与公共层
- [x] 1.1 编写 `database/migrations/2026-12-16-auto-review.sql` 与 `mysql-init.sql` 同步；在 MySQL 8.0.44 实跑：旧库 4 条 pending 全部迁为 manual_pending，重复执行幂等，fresh init 通过。
- [x] 1.2 `GlobalExceptionHandler` 将 `ConcurrencyFailureException`/`DuplicateKeyException` 映射 409；实测 20 位教师并发直订同一时段：1 成功 + 19×409 + 0×500（日志 10 次并发冲突）。
- [x] 1.3 `BookingProperties` 增三配置并写入 application.yml；`TimeUtils` 增 floor/nextBatchAt、batchIdOf/parseBatchId；单测 `batchTimeMath` 通过。

## 2. 提交与状态机
- [x] 2.1 学生创建双条件校验+estimatedBatchAt+最早可约提示；实测 B1（<15 分钟 400）B2（≥15 分钟 auto_pending 且预计批次正确）B3（人工<30 分钟 400）；教师路径实测不变。
- [x] 2.2 `insertIfNoConflict` 仅判 approved；学生普插入允许重叠共存；实测 S4（3 条重叠待审共存）、S7（冲突+同意换房可提交 / 不同意 409）。
- [x] 2.3 新状态+文案（BizLabels/status-tag）；撤回改条件更新；实测 S9 随时撤回、S10 撤回与批次并发终态唯一。
- [x] 2.4 `PurposeClassifierImpl` + `review-rules.json`（多义判定→完整性 needAny→短含糊词）；单测 purposeClassificationTable 覆盖 8 类输入；实测 S3 三类分流。

## 3. 批次与分配
- [x] 3.1 `ReviewBatchJob` cron `0 0/15 * * * *`（可配置关闭）；批次主键防重入+中断重跑；实测 S5b 重复触发幂等、R3 三并发触发仅 1 行批次、S11 缓冲不足 timely_missed。
- [x] 3.2 `AllocationSolverRouter`(OR-Tools 优先+回溯兜底)，分层三阶段（高→低→保留原选加权+容量适配+房间序号）；单测 4 项（换房凑总量/优先级/相邻/容量停用换房同意）全过；实测批次 solver=OR_TOOLS:OPTIMAL。
- [x] 3.3 `ReviewBatchApplier` lockRoom 内复核→条件更新 auto_pending→approved；锁竞争重试一次；通知 try/catch 不阻断分配（grill 自查补丁，见 5.1）；密码按实际房间实测 S5。
- [x] 3.4 集成 41 项 + 并发 8 项 + 边界 6 项全部通过：同批三种结果 S5/S6/S7、教师+批次并发 DB 无重叠 R2、重复触发 R3、撤回并发 S10、相邻/容量/停用单测。

## 4. 人工审核与展示
- [x] 4.1 review 四动作 + 兼容 decision；supplement 要求后学生补充重识别入批（S8）；30 分钟超时转 timely_missed（S11）；锁内复核冲突容量（S7）。
- [x] 4.2 日程 occupied 增「待审核」标签（不泄露身份）实测 S12；toVO 增 originalRoomId/swapped/failReason 等；密码按实际房间 S5。
- [x] 4.3 小程序全部页面改造完成；`npm run check` 结构检查通过；单测新增 auto-review-ui 3 项通过。**环境限制**：WCC 编译器为 x86 二进制，arm64 沙箱无法执行 compile-mini 与 2 个依赖 WCC 渲染的旧测试；对比度测试失败为主干既有问题（tokens.wxss 未改动）。
- [x] 4.4 docs/api.md（新状态/新接口/三态/设备限制）、docs/architecture.md（批次与分配章节）已更新；`openspec validate --strict` 通过。

## 5. 验收（grill-me）
- [x] 5.1 grill-me 验收核对完成：逐条对应 spec 12 项 Requirement 的测试证据；发现并修复 1 处（通知失败会回滚分配→已 try/catch 隔离）与 1 处优化（换房未考虑容量适配→第 3 层目标加入容量适配+房间序号，实测改派 7081 而非 7119）。
## Workflow follow-up
- `@Scheduled` 定时器在真实整点边界的自动触发未等待实测（与手动触发共用 `runBatch` 同一路径，手动触发已验证）；上线前在部署环境观察一轮 00/15/30/45 触发日志。
- WCC 编译与 2 个依赖 WCC 的渲染测试需在 x86 环境或微信开发者工具复验；3 个前端旧测试失败为环境/主干既有问题，与本次改动无关。
- 班会/作业拍摄示例词表与高优先级资格限制待学院确认（改 `review-rules.json` 即可，不改代码）；设备要求筛选本期未做（已在 api.md 说明）。
