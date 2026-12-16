# 自动审核与冲突分配改造说明（2026-12-16）

> 对应 OpenSpec 变更：`openspec/changes/auto-review-and-conflict-allocation/`
> 开发说明来源：《会议室预约_自动审核与冲突分配开发说明》v1.0 讨论稿

## 1. 解决什么问题

改造前，学生预约存在两个结构性问题：

1. **管理员必须近乎全天在线**：学生提交即 `pending`（待确认），要管理员逐条审批才算成功；到开始时间仍未审批就自动失效。9:31 提交 9:35 的会议，管理员没在 4 分钟内处理就用不上。
2. **一条待审核申请就锁死时段**：冲突判定把 `pending` 当成已占用，第一个提交的人（哪怕长期没人审）会把房间锁到开始前，别人直接 409，也无法知道里面只是条没审的申请。

同时顺带解决一个前期并发实测发现的问题：多人同时提交同一会议室时，锁表的 `INSERT IGNORE` 共享锁升级会产生数据库死锁，50 路并发实测 39 个请求收到 500「服务异常」而不是可理解的冲突提示。

改造目标（按《开发说明》）：学生预约改为**每 15 分钟集中自动审核**；冲突时**按借用理由优先级分配房间**；允许用户同意后**改派其他合适会议室**；待审核**不占用房间**；每个申请都有明确的终态与通知。

## 2. 三条已确认的业务决策

| 决策 | 结论 | 影响 |
|---|---|---|
| 提前量口径 | **双条件**：开始 ≥ 提交+15 分钟，且下一批次时间（每小时 00/15/30/45）+ 1 分钟处理缓冲 ≤ 开始；不满足提交时直接拒绝并告知最早可约时间 | 不做「即时处理通道」，所有学生申请统一走批次，每一次提交的结果都在开始前确定 |
| 同优先级公平 | **总量优先 + 提交时间弱偏好**：先最大化高优先级成功数，再最大化低优先级成功数，最后偏好早提交者保留原选房间、容量适配、房间序号 | 接受「早提交者可能为整体安排被换房」 |
| 人工审核 | **不占房**；日程显示「有待审核申请」第三态；**开始前 30 分钟**未处理自动转「未能及时审核」并通知 | 管理员不必实时在线，用户有至少 30 分钟补救时间 |

其他约定：设备要求筛选本期不做（申请不收集设备字段，换房候选只按容量、时段、停用判断，已在 api.md 说明）；班会/作业拍摄的示例词表与高优先级资格限制待学院确认（只改规则配置文件即可）。

## 3. 修改内容

### 3.1 数据库（迁移 + 初始化脚本）

- 新增 `database/migrations/2026-12-16-auto-review.sql`（幂等、可重复执行），并同步 `database/mysql-init.sql`：
  - `reservations` 新列：`original_room_id`（原选房间，`room_id` 为实际分配房间）、`accept_swap`、`category`、`priority`、`rule_version`、`batch_id`、`estimated_batch_at`、`fail_reason`、`supplement_note`；存量数据回填 `original_room_id`
  - 状态约束放行新状态：`auto_pending`（待自动审核）、`manual_pending`（待人工审核）、`unassigned`（未分配）、`timely_missed`（未能及时审核/分配）；存量 `pending` 迁为 `manual_pending`（最保守，不丢单）
  - 新表 `review_batches`（批次记录，主键即批次号如 `b202612161430`，唯一键天然防重复执行）
  - 新索引 `reservations_batch (status, created_at)` 供批次扫描

### 3.2 后端（Spring Boot，新增 9 个文件、修改 16 个）

| 模块 | 文件 | 说明 |
|---|---|---|
| 提交与状态机 | `ReservationServiceImpl` | 学生创建改双条件校验，返回 `estimatedBatchAt` 与最早可约时间提示；理由自动识别后入 `auto_pending` 或 `manual_pending`；教师路径不变（直接确认）；待审核不再占房、可重叠共存；不同意换房且原选已被确认占用时 409，同意换房允许入库；`cancel` 允许待审核随时撤回（条件更新，与批次并发终态唯一）；`review` 扩展为 approve/reject/assign/supplement；新增 `supplement`（学生补充理由后重新识别入批）；toVO 增换房/类别/失败原因等字段，密码按实际分配房间生成 |
| 冲突判定 | `ReservationMapper.insertIfNoConflict` | `NOT EXISTS` 条件由 `status IN ('pending','approved')` 改为 `status = 'approved'`——只有已确认算占用 |
| 状态同步 | `ReservationStatusServiceImpl` | 新增两段落库：`auto_pending` 过开始时间 → `timely_missed`；`manual_pending` 距开始 ≤30 分钟 → `timely_missed`（均带通知） |
| 理由识别 | `PurposeClassifier` / `PurposeClassifierImpl` / `review-rules.json` | 纯规则配置（不训练模型）：班会（优先级 10）、作业拍摄（5）；含糊短词、多义（同时命中两类）、描述不完整、范围外 → 转人工；记录命中类别、优先级、规则版本与原因 |
| 批次调度 | `ReviewBatchJob` | `@Scheduled(cron = "0 0/15 * * * *")`（可用 `booking.policy.review-scheduler-enabled` 关闭，测试时改用手动触发接口）；批次中断超 4 分钟允许重跑 |
| 批次执行 | `ReviewBatchService` / `ReviewBatchServiceImpl` / `ReviewBatchMapper` / `ReviewBatch` | 先插批次行占位（防重入）→ 快照截止时刻前入库的 `auto_pending` → 剩余时间不足缓冲的标 `timely_missed` → 求解 → 逐条落地；记录状态、求解器状态、成功数、失败原因；管理员可手动触发（`POST /api/admin/reservations/batches/run`，同一批次幂等）与查看最近批次 |
| 分配求解 | `AllocationSolver` / `AllocationSolverRouter` / `OrToolsAllocationSolver` / `BacktrackingAllocationSolver` | OR-Tools CP-SAT，分层三阶段求解（最大化高优先级成功数 → 固定后最大化低优先级成功数 → 固定后按加权和择优：保留原选（提交先后加权）、容量适配、房间序号）；硬约束：每申请至多一房、人数不超容量、同房间 `[开始,结束)` 不重叠、不与已确认/停用冲突、未同意换房仅原选房间；时限 2 秒，`FEASIBLE` 如实记录；原生库不可用或求解异常时自动降级纯 Java 回溯（硬约束不破，不保证总量最优，状态标 `BACKTRACKING`） |
| 落地事务 | `ReviewBatchApplier` | 逐条在 `lockRoom`（与教师直订、人工审核共用房间锁）内复核：申请仍 `auto_pending`、房间存在且容量满足、无已确认/停用冲突 → 条件更新 `auto_pending`→`approved` 写实际房间；锁竞争重试一次；复核失败回退 `unassigned` 并说明原因；通知失败 try/catch 不阻断分配（设计说明 §3.7） |
| 并发错误处理 | `GlobalExceptionHandler` | 数据库死锁 / 锁等待 / 唯一键竞争（`ConcurrencyFailureException`、`DuplicateKeyException`）统一映射 **409 CONFLICT**「系统繁忙，请稍后重试」，不再 500 |
| 配置 | `BookingProperties`、`application.yml` | 新增 `min-lead-minutes: 15`、`batch-buffer-minutes: 1`、`manual-review-cutoff-minutes: 30`、`review-scheduler-enabled` |
| 工具 | `TimeUtils`、`BizLabels`、实体/DTO/VO、`ReservationController`、`AdminReservationController`、`LegacyApiController`、`RoomServiceImpl` | 批次时间计算（floor/nextBatchAt、批次号编解码）；新状态与类别文案；`ReservationCreateDTO` 增 `acceptSwap`，`ReviewDTO` 增 `action`/`roomId`；公开日程 `occupied` 增「待审核」标签（不泄露申请人信息）；legacy 接口映射同步 |
| 依赖 | `pom.xml` | 新增 `com.google.ortools:ortools-java:9.15.6755` |

### 3.3 小程序前端

| 页面/组件 | 改动 |
|---|---|
| `pages/booking` | 新增「同意换房」勾选（默认不同意）、预计自动审核时间提示、待审核申请数量提示；原选房间冲突时：学生已勾选同意换房允许提交（服务器改派），否则提示重选；文案更新为「待自动审核 / 待审核不占房」 |
| `utils/availability.js` | 新增 `isPending/pendingOverlap`：「待审核」不阻塞选时段、不构成冲突，仅提示 |
| `components/status-tag` | 新增 4 个新状态的标签文案 |
| `components/schedule-bar` | 时间轴支持橙色「待审核」段；选时段校验忽略待审核类占用 |
| `components/booking-card` | 展示换房信息（原选 → 实际）、转人工原因、未分配/超时原因、补充要求、识别类别 |
| `pages/reservation`（详情） | 新状态说明卡片（待自动审核/待人工审核/未分配/未能及时审核）；换房提示；学生端「补充借用理由」提交与「撤回申请」；管理端审核卡片扩展：拒绝 / 要求补充 / 指定房间并批准 / 批准 |
| `pages/reservations`、`pages/admin-records` | 筛选标签补充新状态 |
| `shared/booking-policy.json` + 同步脚本 | 增 `autoReviewMinLeadMinutes`、`batchBufferMinutes`、`manualReviewCutoffMinutes` |

### 3.4 文档与工件

- OpenSpec 变更 `openspec/changes/auto-review-and-conflict-allocation/`：proposal / design（含 grill-me 澄清记录与决策）/ spec（12 条 Requirement、20 个 Scenario）/ tasks（逐条带验证证据），`openspec validate --all --strict` 通过
- `docs/api.md`：新接口（supplement、批次触发/查询）、新状态说明、三态日程、设备筛选限制
- `docs/architecture.md`：新增「自动审核批次与冲突分配」章节（并修正了与代码不符的早期锁描述）
- 后端单测 `src/test/java/com/campus/roombooking/AutoReviewUnitTest.java`；前端单测 `tests/auto-review-ui.test.js`

## 4. 测试记录

测试环境：沙箱 Linux（arm64）+ MySQL 8.0.44 + JDK 17 + Maven 3.9.9，用本仓库构建出的后端 jar + 真实表结构实跑；无任何 Mock。

### 4.1 后端单元测试（6/6 通过）

| 用例 | 覆盖 |
|---|---|
| `batchTimeMath` | 批次时间取整、下一批计算、批次号编解码 |
| `purposeClassificationTable` | 班会 / 作业拍摄 / 含糊短词（开会、拍摄、学习）/ 多义 / 范围外 / 空白，8 类输入 |
| `solverSwapsEarlierToFitLater` | 总量优先：早提交同意换房者挪房、后提交不换房者保原选，双成功 |
| `solverPriorityLayering` | 班会压过先提交的作业拍摄 |
| `solverAdjacentTimesDoNotConflict` | 首尾相接 14:00—15:00 与 15:00—16:00 可同房 |
| `solverRespectsCapacityBlocksAndSwapConsent` | 容量、停用区间、不同意换房仅原选房间 |

### 4.2 集成测试（HTTP 全流程，41/41 通过）

- **S0/S1**：已开始时段 400；教师直订直接 approved、密码为原房间；距开始 <5 小时取消返回 CANCELLATION_CUTOFF
- **S2**：班会理由 → `auto_pending`、优先级 10、返回预计审核时间、确认前无密码
- **S3**：含糊「开会」/ 范围外 → `manual_pending` 并给出转人工原因；作业拍摄 → `auto_pending` 优先级 5
- **S4**：同房同时段 3 条待审重叠共存（同意/不同意换房均可提交）
- **S5**：批次触发（`solver=OR_TOOLS:OPTIMAL`）；先提交同优先级保原选 7060；同意换房者改派 7081 且密码为 70811234#、`swapped=true`；不同意换房者 `unassigned`；作业拍摄正常获批
- **S5b**：同批次重复触发幂等，已确认数不变
- **S6**：高优先级（班会）压过低优先级（作业拍摄，原选被占不同换房 → 未分配）
- **S7**：已确认冲突时同意换房可提交并改派成功；不同意换房提交被 409 拒绝
- **S8**：管理员要求补充 → 学生补充 → 重新识别回 `auto_pending` → 下一批自动获批；管理员指定房间（容量/停用/冲突校验）→ approved 且密码为指定房间；人工拒绝；兼容旧 `decision` 字段
- **S9/S10**：待审核随时撤回且批次不再确认；撤回与批次并发终态唯一
- **S11**：批次内剩余时间不足缓冲 → `timely_missed`；待人工审核距开始 <30 分钟 → `timely_missed`
- **S12**：日程同时含「已占用」与「待审核」标签且不泄露申请人信息
- **最终一致性**：DB 无重叠 approved 预约；迁移路径验证——旧库 4 条 `pending` 全部迁为 `manual_pending`，迁移脚本重复执行幂等，全新 `mysql-init.sql` 初始化通过

### 4.3 并发测试（8/8 通过）

| 用例 | 结果 |
|---|---|
| 20 位教师并发直订同一会议室同一时段 | 恰好 1 成功 + 19 个 409 + **0 个 500**（改造前同场景 50 并发 39 个 500）；DB 该时段 approved 仅 1 条 |
| 教师直订 与 学生批次 同刻竞争同房间 | 教师 200 成功；10 条学生申请 4 条改派到 4 个不同房间、6 条未分配；DB 无重叠 approved |
| 3 个并发触发同一批次（幂等） | 3 个都 200 返回同一批次，`review_batches` 仅 1 行，该时段 approved 仅 1 条（不重复分配） |

### 4.4 实时边界测试（6/6 通过，在真实时钟窗口内执行）

距开始 <15 分钟 → 400 提示最少提前 15 分钟；≥15 分钟 → `auto_pending` 且预计批次 = 下一个 15 分整点；需人工审核且距开始 <30 分钟 → 400；手动触发批次正常；边界申请获批且密码为实际房间；超出范围的批次截止时刻 → 400。

### 4.5 前端检查

- `npm run check` 结构检查通过；新增 `tests/auto-review-ui.test.js` 3 项通过（待审核不阻塞选时段 / 新状态文案 / 日程条待审核标记与选中校验）
- **环境限制**：WCC 编译器为 x86 二进制，arm64 沙箱无法执行 `compile-mini` 与 2 个依赖 WCC 渲染的旧测试；对比度测试失败为主干既有问题（本次未改 `tokens.wxss`）

## 5. 验收过程中发现并修复的问题（grill-me 审查）

1. **通知异常会回滚整个分配**：`ReviewBatchApplier` 三处通知推送加 try/catch 隔离（设计说明 §3.7「消息发送失败不影响分配结果」）。
2. **换房未考虑容量适配**：实测 2 人会议被派到 100 人房间 → 第 3 层目标加入「容量适配（优先刚好够用）+ 房间序号」，重测正确改派 7081。

## 6. 已知限制与后续验收项

- `@Scheduled` 在真实整点边界（00/15/30/45）的自动触发尚未等待实测（与手动触发共用 `runBatch` 同一路径，后者已验证）；上线前在部署环境观察一轮触发日志
- WCC 编译与 2 个渲染测试需在 x86 环境 / 微信开发者工具复验；微信真机全流程未验
- OR-Tools 原生库在 Windows 一键启动（`start.bat`）下的可用性待核实；不可用时自动降级回溯求解，功能不受影响（求解质量标记为 BACKTRACKING）
- 班会/作业拍摄词表、高优先级资格限制待学院确认（改 `review-rules.json` 即可）；设备要求筛选本期不做
