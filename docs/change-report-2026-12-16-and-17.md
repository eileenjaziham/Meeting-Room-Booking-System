# 今日改造汇总说明（2026-12-16 ～ 12-17）

> 本文合并汇总两天内全部改动：改了什么、为了解决什么问题（附具体使用场景）、做了哪些测试。
> 对应 OpenSpec 变更（`Meeting-Room-Booking-System/openspec/changes/`）：
> `auto-review-and-conflict-allocation`（12-16）、`declare-purpose-type`（12-17）、`add-purpose-categories`（12-17）。
> 两份分主题详细文档见附录：`docs/auto-review-and-conflict-allocation.md`、`docs/purpose-type-and-categories-2026-12-17.md`。

---

## 一、要解决的问题（场景化）

### 场景 1：管理员必须 24 小时在线（结构性缺陷）

**改造前**：学生提交即 `pending`（待确认），要管理员逐条点“通过”才生效，到开始时间仍没人审就自动失效。

> 例：学生 9:31 提交 9:35 的会议申请。4 分钟内管理员必须正好在线点通过，否则学生到点用不上——系统把“管理员全天值班”变成了隐含前提。

**改造后**：每 15 分钟（00/15/30/45 分）自动批次审核。学生申请按类别自动识别 → 进批次 → 自动分配房间；只有识别不了（或选“其他”）才转人工，且人工审核有明确截止（开始前 30 分钟）与超时处理。

### 场景 2：一条没审的申请就把时段锁死

**改造前**：冲突判定把 `pending` 当已占用——第一个提交的人（哪怕十小时没人审）把房间锁到开始前，别人来订直接 409，也不知道里面只是条没审的申请。

> 例：某人 10:00 提交“有事”的申请就不管了，房源被占一天，管理员也没处理。

**改造后**：**只有已确认（approved）才占用房间**；待审核申请（待自动审核/待人工审核）不锁房、可重叠共存。日程时间轴显示第三态橙色“待审核申请（不占房，可继续提交）”。

### 场景 3：多人同时抢同一会议室直接 500“服务异常”

**实测发现（改造前）**：20 位教师并发直订同一时段，锁表 `INSERT IGNORE` 共享锁升级触发数据库死锁，50 路并发实测 **39 个请求收到 500** 而不是可理解的冲突提示。

**改造后**：数据库死锁/锁等待/唯一键竞争统一映射为 **409 CONFLICT“系统繁忙，请稍后重试”**。复测：20 位教师并发直订 = 1 成功 + 19×409 + **0×500**。

### 场景 4：同一时段多人竞争，谁该拿房？

**改造前**：先到先得，先提交者独占。

**改造后**：按用途类别优先级分配（**学术会议/班会 10 > 团学会议 8 > 作业拍摄 5**）；允许用户勾选“同意换房”，冲突时自动改派到其他容量合适的空闲会议室。

> 例：学生甲（班会，同意换房）和学生乙（班会，不同意换房）同时抢 7060。批次结果：乙保原选 7060；甲改派 7081，页面标注“已按换房意愿由 7060 改派至 7081，请使用 7081 的密码”（密码自动按实际房间生成 70811234#）。

> 例：作业拍摄（低优先级）先提交、班会（高优先级）后提交，抢同一房间 → 班会获胜；若作业拍摄同意换房且有空房则换房成功，否则“未分配”并说明原因。

### 场景 5：教师预约与学生申请并存

> 例：教师 11:00 直接订下 7060 的 13:00—14:00（免审直接成功）。同时有两名学生有该时段的待自动审核申请：同意换房的学生批次里改派 7081，不同意换房的转“未分配”。**教师与学生批次同刻并发写入时，数据库层面保证至多一条重叠的已确认预约**（实测 DB 无重叠 approved）。

### 场景 6：关键词识别命中率太低（12-17 迭代）

第一天落地的是“自由文本 → 关键词规则识别”，实际用下来命中率很低：

| 用户随手写的 | 旧规则判定 | 结果 |
|---|---|---|
| “班会” | 班会要求描述完整（须带“级/召开/讨论”等词） | 转人工 |
| “拍摄” | 命中含糊词 | 转人工 |
| “周三下午团学例会” | 团学会议不在支持范围 | 转人工 |

**改造后**：表单改为**五档单选**，选类别就按类别走自动审核（写“班会”两个字也能过）：

| 选项 | 优先级 | 自动预填模板 | 分流 |
|---|---|---|---|
| 班会 | 10 | “2024级1班召开班会，讨论班级事务” | 待自动审核 |
| 团学会议 | 8 | “xxx部门会议使用” | 待自动审核 |
| 学术会议 | 10 | “xxx部门会议使用” | 待自动审核 |
| 作业拍摄 | 5 | “课程小组拍摄作业展示视频” | 待自动审核 |
| 其他（转人工审核） | — | 清空 | 待人工审核（须提前 30 分钟） |

- 模板**只在输入框为空或等于另一模板时替换，不覆盖用户自写内容**；选“其他”清空模板并提示转人工。
- **防“人人都选班会”**：声明与用途文本完全不符时（文本不含该类别任何信号词）打 `spot_check=1` 抽查标记 + 审计日志 `reservation.declare-mismatch`，**不阻塞不拒绝**；管理端详情展示“需抽查”提示，后续可按学院口径追责。
- **兼容**：不传 `purposeType` 的旧客户端、学生补充理由，仍走原关键词规则兜底，行为不变。
- 新增团学会议(8)/学术会议(10)后，求解器优先级分层从“二元高/低”泛化为**按档位逐层最大化**（10 → 8 → 5），避免 8 分和 5 分被压成同一档。

---

## 二、三条已确认的业务决策（实现依据）

| 决策 | 结论 |
|---|---|
| 提前量口径 | **双条件**：开始 ≥ 提交+15 分钟，且下一批次时间 + 1 分钟处理缓冲 ≤ 开始；不满足提交时直接 400 并告知最早可约时间；不做即时处理通道 |
| 同优先级公平 | **总量优先 + 提交时间弱偏好**：先最大化高优先级成功数，再低优先级，最后同优先级内偏好早提交者保原选、容量适配（优先刚好够用的房间）、房间序号 |
| 人工审核 | **不占房**；日程显示第三态；**开始前 30 分钟**未处理自动转“未能及时审核”并通知 |

其他：设备要求筛选本期不做（已在 api.md 说明）；词表/优先级/超时均可改配置（`review-rules.json`、`application.yml`），不改代码。

---

## 三、修改内容清单

### 3.1 数据库

| 文件 | 内容 |
|---|---|
| `database/migrations/2026-12-16-auto-review.sql`（新） | reservations 增列：`original_room_id`（原选）/`accept_swap`/`category`/`priority`/`rule_version`/`batch_id`/`estimated_batch_at`/`fail_reason`/`supplement_note`；状态约束放行 `auto_pending/manual_pending/unassigned/timely_missed`；新表 `review_batches`（主键=批次号，防重入）；存量 `pending` 迁 `manual_pending`；扫描索引 |
| `database/migrations/2026-12-17-purpose-type.sql`（新） | reservations 增列：`declared_type`、`spot_check` |
| `database/migrations/2026-12-04-checkin.sql`（修） | 状态约束改为当前全集——修复“对已升级库重放旧迁移时约束被收窄、拒绝新状态数据（ERROR 3819）”的事故 |
| `database/mysql-init.sql`（同步） | 上述新列/新表/新状态约束全部并入全新初始化脚本 |

所有迁移幂等（information_schema 判存在再改），可重复执行，不清数据。

### 3.2 后端（Spring Boot + MyBatis-Plus + MySQL 8）

新增 13 个文件：`ReviewBatch`/`ReviewBatchMapper`、`ReviewBatchService`+`Impl`、`ReviewBatchApplier`、`ReviewBatchJob`、`AllocationSolver`、`AllocationSolverRouter`（含纯 Java 回溯兜底）、`OrToolsAllocationSolver`、`PurposeClassifier`+`Impl`、`review-rules.json`、`start-mac.sh`；修改 19 个文件：

| 模块 | 关键改动 |
|---|---|
| 提交与状态机 `ReservationServiceImpl` | 学生双条件校验 + `estimatedBatchAt` + 最早可约提示；理由声明/识别分流 `auto_pending`/`manual_pending`；待审不占房可重叠；冲突+同意换房可提交、不同意 409；撤回（条件更新，与批次并发终态唯一）；`review` 扩展 approve/reject/**assign 指定房间**/**supplement 要求补充**；学生 `supplement` 补充理由后重新识别入批；新状态超时落库（auto 过点、manual 距开始 30 分 → `timely_missed`）；密码按实际分配房间；VO 增换房/类别/抽查/失败原因等字段 |
| 冲突判定 `ReservationMapper.insertIfNoConflict` | `NOT EXISTS` 条件改为只认 `status='approved'` |
| 批次调度 `ReviewBatchJob` | `@Scheduled(cron="0 0/15 * * * *")`（可配关闭）；`review_batches` 主键防多实例/重复触发；中断超 4 分钟允许重跑 |
| 批次执行 `ReviewBatchServiceImpl` | 快照截止前入库的 auto_pending → 剩余时间不足缓冲标 timely_missed → 求解 → 逐条落地；管理员手动触发/查批次接口 |
| 分配求解 `OrToolsAllocationSolver` | CPU CP-SAT 分层：按优先级档位（10→8→5…）逐层最大化并固定 → 保留原选（提交先后加权）+ 容量适配 + 房间序号；硬约束：每申请至多一房、容量、同房 `[start,end)` 不重叠、不与已确认/停用冲突、未同意换房仅原选房；2 秒时限不误报；原生库不可用自动降级回溯 |
| 落地事务 `ReviewBatchApplier` | 逐条 `lockRoom`（与教师直订、人工审核共用锁）内复核（仍 auto_pending/容量/无已确认与停用冲突）→ 条件更新转 approved；锁竞争重试一次；**通知失败 try/catch 不阻断分配** |
| 并发错误 `GlobalExceptionHandler` | `ConcurrencyFailureException`/`DuplicateKeyException` → 409 CONFLICT（消灭 500） |
| 理由识别 `PurposeClassifierImpl` | 声明已知类别→按该类与优先级（含 signals 轻校验→spotCheck）；`other`/未知→转人工；缺省→关键词规则兜底；记录规则版本 |
| 配置 | `BookingProperties`/`application.yml`：`min-lead-minutes:15`、`batch-buffer-minutes:1`、`manual-review-cutoff-minutes:30`、`review-scheduler-enabled` |
| 其他 | `TimeUtils` 批次时间/批次号编解码；`BizLabels` 新状态与五类类别文案；`RoomServiceImpl` 日程三态（已占用/待审核/停用）；`ReviewDTO` 增 action/roomId；`ReservationCreateDTO` 增 acceptSwap/purposeType；`LegacyApiController` 映射同步；`pom.xml` 增 `ortools-java:9.15.6755` |

### 3.3 小程序前端

| 页面/组件 | 改动 |
|---|---|
| `pages/booking` | **用途类别五档单选芯片 + 模板预填**（新 util `purpose-type.js`）；「同意换房」勾选；预计审核时间/待审核数量提示；各档分流文案；提交携带 `acceptSwap/purposeType` |
| `utils/availability.js` | 「待审核」不阻塞选时段不构成冲突，仅提示 |
| `components/status-tag` | 新增 4 个状态文案（待自动审核/待人工审核/未分配/未能及时审核） |
| `components/schedule-bar` | 时间轴橙色“待审核申请”段与图例；选时段忽略待审核 |
| `components/booking-card` | 换房标注（原选 → 实际）、转人工/未分配/超时原因、补充要求、识别类别 |
| `pages/reservation`（详情） | 新状态说明卡；换房提示；学生端补充理由+撤回；管理端审核卡：拒绝/要求补充/**指定房间并批准**/批准；抽查提示 |
| `pages/reservations`、`pages/admin-records` | 状态筛选标签补齐新状态 |
| `shared/booking-policy.json` | 增 `autoReviewMinLeadMinutes/batchBufferMinutes/manualReviewCutoffMinutes` |

### 3.4 文档与工件

- 三个 OpenSpec 变更（proposal/design/spec/tasks 齐全，`openspec validate --all --strict` 10/10 通过）
- `docs/api.md`（新状态/新接口/三态/类别/purposeType/spotCheck）、`docs/architecture.md`（批次与分配章节）
- 启动脚本：`Meeting-Room-Booking-System-Backend/start-mac.sh`（检查 MySQL→跑全部迁移→启动 jar）、`Meeting-Room-Booking-System/start-miniprogram-mac.sh`

---

## 四、测试记录（全部真实环境实跑，无 Mock）

环境：沙箱 Linux(arm64) + MySQL 8.0.44 + JDK 17 + Maven 3.9.9，真实 jar + 真实表结构。

| 测试 | 结果 | 要点 |
|---|---|---|
| 后端单元测试（`AutoReviewUnitTest`） | **9/9** | 批次时间计算；关键词识别 8 类输入；声明类别（班会/团学=8/学术=10/乱写抽查/other/旧规则兜底）；求解器：换房凑总量、二元与多档优先级（10>8>5）、相邻时段不冲突、容量/停用/换房同意 |
| 集成测试（HTTP，`it_auto_review.py`） | **41/41** | 提交/识别分流/待审重叠共存/同批分配（换房、未分配、保原选）/密码按实际房间/重复触发幂等/人工审核四动作/补充理由再入批/撤回与批次并发/两种超时/三态日程不泄露身份/DB 无重叠 approved/迁移路径（旧库 4 条 pending→manual_pending，重复执行幂等） |
| 并发测试（`race_it.py`） | **8/8** | 20 教师并发：1 成功+19×409+0×500；教师与批次同刻竞争无重叠；3 并发触发同批次仅执行一次 |
| 实时边界测试（`boundary_it.py`，真实时钟窗口） | **6/6** | <15 分钟 400；≥15 分钟预计批次正确；人工<30 分钟 400；非法批次截止 400 |
| 声明类别集成（`it_purpose_type.py`） | **9/9** | 声明+短文本→auto 10 无抽查；声明+乱写→auto 10+spot_check+审计；other→manual；不传→旧规则不变；批次正常分配出密码 |
| 新类别冒烟（`it_categories.py`） | **2/2** | 团学会议→auto 8、学术会议→auto 10、类别中文名正确 |
| 迁移全链路（`run_fixcheck.sh`） | 通过 | 含新状态数据的库上重放 init+全部迁移通过；非法状态仍被约束拒绝；全量重复执行幂等 |
| 前端单测 | **5/5**新增 | `auto-review-ui.test.js` 3 项（待审核不阻塞/状态文案/日程条）；`purpose-type.test.js` 2 项（五档模板/切换不覆盖自写） |
| 前端结构检查 `npm run check` | 通过 | 20 页面/10 组件/62 JS/33 JSON；预约规则与 shared 一致 |

**环境限制（如实记录）**：WCC 编译器为 x86 二进制，arm64 沙箱无法执行 `compile-mini` 与 2 个依赖 WCC 渲染的旧测试；对比度测试失败为主干既有问题（未改 `tokens.wxss`）。

---

## 五、过程中发现并修复的问题

1. **通知异常会回滚整个分配**（grill-me 审查发现）→ 落地器三处通知 push 加 try/catch 隔离，记录日志不阻断（对应设计说明“消息发送失败不影响分配结果”）。
2. **换房不考虑容量适配**（测试发现 2 人会议被派到 100 人房间）→ 目标函数加入容量适配+房间序号，复测正确改派 7081。
3. **旧迁移重放导致 `ERROR 3819`**（用户 Mac 实跑发现）→ 2026-12-04 迁移的状态约束改为当前全集，并在沙箱复现验证修复。
4. **“班会”两个字就能自动审核后，如何防乱选** → 抽查标记 + 审计日志（不阻塞）。

---

## 六、已知限制与后续验收项

- `@Scheduled` 在真实整点边界的自动触发未等待实测（与手动触发共用 `runBatch` 同一路径，后者已验证）；上线前观察一轮触发日志。
- 小程序新界面（选项、模板、待审核段）在微信开发者工具/真机的渲染需本机确认。
- OR-Tools 原生库在 Windows `start.bat` 环境可用性待核实（不可用自动降级回溯，功能不受影响）。
- 词表、优先级（学术会议是否最高档）、抽查是否需要惩罚，待学院确认——都只改 `review-rules.json`/配置，不改代码。
- 设备要求筛选本期不做。

---

## 七、本地生效步骤

```bash
# 后端（自动执行全部迁移，幂等）
cd ~/yuyue/Meeting-Room-Booking-System-Backend
# 先 Ctrl+C 停掉旧后端，然后：
./start-mac.sh
# 看到 Started MeetingRoomBookingApplication；健康检查 http://127.0.0.1:3000/api/health

# 前端：微信开发者工具重新编译；或
cd ~/yuyue/Meeting-Room-Booking-System && ./start-miniprogram-mac.sh
```

测试账号：`demo-student/student123`（学生）、`demo-student2/student123`（学生乙）、`demo-teacher/teacher123`（教师免审）、`demo-admin/admin123`（管理员）、`demo-guest/guest123`（未核验）。
