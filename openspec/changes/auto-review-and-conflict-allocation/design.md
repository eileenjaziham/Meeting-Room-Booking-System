## Context
后端为 Spring Boot + MyBatis-Plus + MySQL 8（`Meeting-Room-Booking-System-Backend`），小程序前端在 `Meeting-Room-Booking-System`。现有防冲突机制为 `scope_locks` 按房间行锁 + `INSERT ... SELECT ... WHERE NOT EXISTS` 原子插入。本变更落地《会议室预约_自动审核与冲突分配开发说明》v1.0 讨论稿。

## Grill-me 澄清记录
### 已确认事实
- 开放日期仍为当天及之后 6 天；开放时间 08:00—22:00；容量、必填项、身份核验、5 小时取消提前量等既有规则不变。
- 教师预约直接确认；学生预约经批次；管理员审核入口已存在（`review`）。
- 房间有 `capacity` 与自由文本 `equipment`；公开占用接口不泄露申请人信息。
- 现有并发实测：50 路抢同一时段 39 个 500（锁表 `INSERT IGNORE` 共享锁升级死锁），本变更顺带要求把死锁/锁失败对客户端表现为可重试的冲突而非 500。

### 方案决策（用户已按建议拍板）
1. **提前量 = 双条件**：`startAt >= submitAt + 15min` 且 `nextBatchAt + buffer(1min) <= startAt`，不满足提交时直接 400 并给出最早可约时间；**不做即时处理通道**。
2. **同级公平 = 总量优先 + 提交时间弱 tie-break**：分层目标——先最大化高优先级成功数，再最大化低优先级成功数，最后偏好早提交者保留原选房间；接受“早提交者可能被换房”。
3. **人工审核不占房**；日程显示“有待审核申请”第三态；**开始前 30 分钟**未处理自动转 `timely_missed`（配置 `manualReviewCutoffMinutes=30`）。
4. **设备要求本期不做筛选**（沿用说明 §6.1 允许项）：申请不收集设备要求字段；换房候选按容量 + 空闲判断；在接口文档与页面文案中说明该限制。
5. 人工审核“要求补充理由”后，申请重新进入**下一轮自动审核**（管理员也可直接处理）。

### 待人工确认（不阻塞开发，按上述默认执行）
- 班会/作业拍摄的具体示例词表、是否限制高优先级资格（学院确认后调规则文件即可，不改代码结构）。
- 换成“开始前 5 分钟”或其他超时值只改配置。

### 待外部核实
- OR-Tools 原生库在部署环境（含 Windows 一键启动）可用性；已内置纯 Java 回溯兜底实现，求解器不可用时自动降级并在批次记录标记 `solver_status`。

## Goals / Non-Goals
- 目标：无人工干预下每 15 分钟完成学生申请分配；冲突、并发、重试下至多一条重叠已确认预约；每个申请都有明确终态与通知。
- 非目标：设备筛选、跨房间设备匹配、周期预约、即时处理通道、高优先级资格限制。

## Decisions
- **状态机**：新增 `auto_pending`（待自动审核，默认入库状态）、`manual_pending`（待人工审核）、`unassigned`（本轮未分配）、`timely_missed`（未能及时审核/分配）。`pending` 仅作存量兼容保留（迁移后不再产生；存量 `pending` 迁为 `manual_pending`）。占房仅认 `approved`。
- **冲突判定**：`insertIfNoConflict` 的 `NOT EXISTS` 条件由 `status IN ('pending','approved')` 改为 `status = 'approved'`。学生申请（auto_pending/manual_pending）允许与已确认预约重叠入库（同意换房时），由分配阶段解决；不同意换房且原选房间已确认冲突时提交直接 400。
- **锁失败处理**：`GlobalExceptionHandler` 将 `DeadlockLoserDataAccessException` / `CannotAcquireLockException` / 锁等待超时统一映射为 409 `CONFLICT`“系统繁忙，请稍后重试”，不再 500。
- **批次**：`review_batches` 表，主键批次号形如 `b20261216-1430`（批次截止时刻）。`@Scheduled(cron="0 0/15 * * * *")`；启动时插入批次行（唯一键防多实例重复）；只做 `created_at <= deadline` 的 `auto_pending` 快照；处理时 `startAt < now + buffer` 的直接 `timely_missed`。批次结束更新 status（success/partial/failed）与 solver_status、retry_count；已存在的批次号再次触发直接跳过（幂等）。
- **理由识别**：`PurposeClassifier` 纯规则实现，规则放在 `review-rules.json`（关键词、必须说明要素、含糊词、范围外词、版本号），输出 category/priority/ruleVersion。班会=10，作业拍摄=5；命中多类或含糊 → `unknown` → `manual_pending`；不在范围的正常描述也转人工（不拒绝）。
- **分配模型**：`AllocationSolver` 接口 + `OrToolsAllocationSolver`（CP-SAT，分层多次求解固定上层：先高优先级成功数最大，再低优先级成功数最大，最后最大化 Σ 早提交且保原选的权重）+ `BacktrackingAllocationSolver` 兜底。候选房间 = 原选房间 ∪（同意换房时）同容量满足的空闲房间。硬约束：每申请至多一房；容量；`[start,end)` 不重叠；不与已确认预约与停用重叠；不同意换房仅原选房。求解时限 2s；无解/超时不得误报成功。
- **落地事务**：逐条分配结果在事务内 `lockRoom(房间)`（多房间按 id 排序加锁防死锁）后复核：申请仍为 `auto_pending`、房间仍存在且无 approved/停用冲突 → 条件更新转 `approved` 并写实际 `room_id`；复核失败则该条回退为 `unassigned`（原因=并发冲突）或重试一次。通知失败不回滚，通知记录重试字段。
- **人工审核**：`review` 签名扩展 `action`：approve / reject / assign(指定房间) / supplement(要求补充)；supplement 后申请回 `auto_pending` 等下一批。截止：`sync` 中 `manual_pending` 且 `startAt - now <= 30min` → `timely_missed`；`review` 不允许确认已开始预约；审核在房间锁下复核冲突与容量。
- **撤回**：`cancel` 放开 `auto_pending`/`manual_pending` 随时撤回（记为 `cancelled`，`cancellationType=self`，不受 5 小时限制）；已确认预约仍按 5 小时。批次落地事务内复核状态，已撤回不得确认。
- **密码**：`toVO` 按实际 `room_id` 生成，仅本人或管理员且 `approved` 时返回；换房后自然显示实际房间密码。
- **日程三态**：公开占用接口增加 `pendingCount`/`hasPending` 标记（不暴露申请人），前端时间轴三色；三态不影响学生继续提交。
- **迁移**：`database/migrations/2026-12-16-auto-review.sql`：ALTER `reservations` 加列（original_room_id、accept_swap、category、priority、rule_version、batch_id、estimated_batch_at、fail_reason、supplement_note），替换状态 CHECK 约束，新建 `review_batches`；存量 `pending` → `manual_pending`；`mysql-init.sql` 同步更新。

## Risks / Trade-offs
- 权重式 tie-break 是“近似先到先得”，测试断言按“先最大化总数”编写；若学院要求严格先到先得需改目标函数（设计已隔离在 Solver 内）。
- 设备要求本期不采集，换房只保证容量与时间；文案需明确。
- OR-Tools 原生库首次加载约 1-2s，调度层预热一次。
- 定时任务单实例部署下无并发，多实例由批次唯一键保护。

## Migration Plan
1. 先执行 `2026-12-16-auto-review.sql`（幂等 IF NOT EXISTS 风格）；
2. 部署后端后，新提交走新状态机；存量 `pending` 已转 `manual_pending` 供管理员处理；
3. 回滚：保留原始预约数据与审计；新状态行人工置回 `pending` 需停批次任务。

## Open Questions
见“待人工确认”两项，均有默认值不阻塞。
