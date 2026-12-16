# 用途类别声明式自动审核迭代说明（2026-12-17）

> 对应 OpenSpec 变更：`openspec/changes/declare-purpose-type/`、`openspec/changes/add-purpose-categories/`
> 前置变更：`auto-review-and-conflict-allocation`（2026-12-16，见 `docs/auto-review-and-conflict-allocation.md`）

## 1. 这次修改要解决什么问题

2026-12-16 落地的自动审核方案里，学生预约走“理由文本 → 关键词规则识别”分流：识别出「班会」或「作业拍摄」进自动审核批次，识别不出来转人工。实际用起来暴露了三个问题：

### 场景一：关键词命中率太低，自动审核形同虚设

| 用户实际写的 | 改造前规则判定 | 结果 |
|---|---|---|
| “班会” | 班会有完整性要求（须含“级/同学/召开/讨论”等词），单写“班会”不完整 | 转人工审核 |
| “拍摄” | 短文本命中含糊词，直接判含糊 | 转人工审核 |
| “周三下午团学例会” | 团学会议不在支持范围内 | 转人工审核 |
| “课题组组会讨论” | 不在支持范围内 | 转人工审核 |

用户随手一写就掉进人工审核，管理员该处理量没减下来，大多数申请实际上又回到了“等管理员在线”的老路。

### 场景二：常见场景缺两类，覆盖不足

学生日常最常说的是「团学会议」（学生会/团委/团总支例会）和「学术会议」（课题组组会、学术讨论会），这两类此前只能选“其他”转人工。

### 场景三：优先级只有高/低两档，新增类别后会出现平级误判

原求解器把“优先级 ≥10 的当高层、其余一律低层”。新增团学会议（8 分）后，8 分的团学会议和 5 分的作业拍摄会被压成同一档，争抢同一房间时退化为先到先得，与“团学会议优先于作业拍摄”的业务意图不符。

### 附带修的两个小问题

- **旧迁移脚本重放的风险**：`2026-12-04-checkin.sql` 里的状态约束只列了当日状态全集；在已升级（含自动审核新状态）的库上按顺序重放旧迁移，会把约束收窄并拒绝存量新状态数据（MySQL ERROR 3819）。已把约束改为当前全集并加注释说明。
- **Mac 本地启动麻烦**：新增 `start-mac.sh`（后端一键启动：检查/拉起 MySQL → 幂等执行全部迁移 → 启动 Spring Boot）与 `start-miniprogram-mac.sh`（调微信开发者工具 CLI 打开小程序）。

## 2. 修改方案：用户声明类别为主 + 轻校验兜底

把「自由文本关键词识别」改为「学生自选类别声明为主，关键词规则降为兜底」：

### 2.1 表单五档单选（取代靠措辞猜）

| 选项 | 类别码 | 优先级 | 自动预填模板 | 分流 |
|---|---|---|---|---|
| 班会 | `class_meeting` | 10（高） | 「2024级1班召开班会，讨论班级事务」 | 待自动审核 |
| 团学会议 | `league_meeting` | 8（中） | 「xxx部门会议使用」 | 待自动审核 |
| 学术会议 | `academic_meeting` | 10（高） | 「xxx部门会议使用」 | 待自动审核 |
| 作业拍摄 | `homework_film` | 5（低） | 「课程小组拍摄作业展示视频」 | 待自动审核 |
| 其他（转人工审核） | `other` | — | 清空模板 | 待人工审核（须提前 30 分钟） |

- 模板只在该输入框为空或等于其他模板时替换，**不覆盖用户自己写的内容**；默认选中“班会”并预填。
- 对应场景一：学生选“班会”写“班会”两个字，也直接进自动审核批次，不再因描述不完整转人工。

### 2.2 轻校验不阻塞：抽查标记 + 审计

声明已知类别后，若用途文本完全不含该类别的任何信号词（规则文件里每类配置 `signals` 词表），只打 `spot_check=1` 并写审计 `reservation.declare-mismatch`，**不降级、不拒绝**，照常进批次。

- 场景：学生选“班会”但用途写“随便写点什么” → 仍按班会（优先级 10）进自动审核，管理端详情看到“用途与声明不符，需抽查”提示；后续学院可依据抽查记录与审计日志对虚假申报走惩罚机制。
- 声明类别的规则版本记为 `<v>-declared`，与关键词兜底路径（`v1`）可区分追溯。

### 2.3 兼容旧行为：缺省走关键词兜底

- 未传 `purposeType`（旧版小程序、学生补充理由）继续走路由关键词规则；新两类的词表（allOf/needAny/signals）也一并补进 `review-rules.json`（团学：团学/团委/学生会/团总支/团支部；学术：学术/研讨/课题/组会/科研）。
- 声明 `other` 或未知值 → 待人工审核，原因“用户选择其他用途，需人工审核”，仍须至少提前 30 分钟。
- 教师直订路径不受影响。

### 2.4 求解器优先级分层泛化（解决场景三）

`OrToolsAllocationSolver` 的分层目标从“二元高/低”改为**按批次中实际出现的优先级档位降序逐层最大化并固定**（如 10 → 8 → 5），再进入原第 3 层（保留原选（提交先后加权）+ 容量适配 + 房间序号）。

- 场景：学术会议(10)、团学会议(8)、作业拍摄(5) 三条申请抢同一房间同一时段 → 学术会议获得；只有团学会议(8) 与作业拍摄(5) 竞争时 → 团学会议获得，不再因为同属“非 10 分”而先到先得。

### 2.5 修改文件清单

**后端（`Meeting-Room-Booking-System-Backend`）**

- `resources/review-rules.json`：新增 `league_meeting`(8) / `academic_meeting`(10) 两类及词表；既有两类补充 `signals`
- `service/PurposeClassifier.java`、`service/impl/PurposeClassifierImpl.java`：`classify(purpose, declaredType)`——声明已知类别直接按该类与优先级返回（含 signals 轻校验 → `spotCheck`）；`other`/未知 → 转人工；缺省回退关键词规则
- `service/impl/ReservationServiceImpl.java`：创建接收 `purposeType`（`normalizeDeclaredType`），写 `declared_type/spot_check`；幂等指纹加入 `purposeType`；补充理由路径清空声明、回到关键词兜底
- `service/impl/OrToolsAllocationSolver.java`：优先级分层泛化为多档逐层
- `entity/Reservation.java`、`dto/ReservationCreateDTO.java`、`vo/ReservationVO.java`、`common/constant/BizLabels.java`：`declared_type`、`spot_check`、`purposeType` 字段与类别中文名（团学会议/学术会议）
- `src/test/java/com/campus/roombooking/AutoReviewUnitTest.java`：新增 3 项单测（见下）
- `start-mac.sh`：Mac 一键启动（含自动跑全部迁移）

**前端（`Meeting-Room-Booking-System`）**

- `miniprogram/utils/purpose-type.js`（新增）：五档类别定义、模板、切换策略纯函数
- `miniprogram/pages/booking/*`：用途类别单选芯片、模板预填、各档审核预期与分流提示、草稿保存；提交携带 `purposeType`
- `miniprogram/pages/reservation/index.wxml`：管理端详情展示抽查/声明类别提示
- `tests/purpose-type.test.js`（新增）：类别与模板、切换不覆盖自写内容 2 项
- `start-miniprogram-mac.sh`：Mac 打开小程序项目

**数据库**

- `database/migrations/2026-12-17-purpose-type.sql`（新增，幂等）：`reservations` 增 `declared_type VARCHAR(40) NULL`、`spot_check TINYINT NOT NULL DEFAULT 0`；`database/mysql-init.sql` 同步
- `database/migrations/2026-12-04-checkin.sql`：状态约束改为当前全集，防止按序重放把约束收窄（ERROR 3819）

**文档与工件**

- `openspec/changes/declare-purpose-type/`、`openspec/changes/add-purpose-categories/`（proposal/design/spec/tasks 齐全）
- `docs/api.md`：`reservation.create` 增 `purposeType`、VO 增 `declaredType/spotCheck`、五类类别与优先级说明

## 3. 做的测试

测试环境：沙箱 Linux（arm64）+ MySQL 8.0.44 + JDK 17 + Maven，构建仓库 jar + 真实表结构实跑，无 Mock。

### 3.1 后端单元测试（9/9 通过，今日新增 3 项）

| 用例 | 覆盖 |
|---|---|
| `declaredPurposeTypeRouting` | 声明“班会”+随意文本 → auto_pending 优先级 10 且 `spotCheck=true`；声明“班会”+“班会” → 优先级 10 且不抽查（不再因描述不完整转人工）；声明 other → 转人工；不传声明 → 走旧关键词规则结果不变 |
| `newCategoriesDeclared` | 声明团学会议 → 优先级 8、学术会议 → 优先级 10；文本无信号词时同样只打抽查不阻塞 |
| `solverMultiTierPriority` | 三档竞争：10 胜 8 胜 5；两档竞争：8 胜 5 |

原有 6 项（批次时间、关键词识别表、换房凑总量、二元优先级、相邻时段、容量/停用/换房同意）继续通过。

### 3.2 集成与回归（HTTP 全流程）

- **用途声明集成 9/9 通过**：声明+“班会”→auto_pending 优先级 10 无抽查；声明+乱写 → auto_pending 优先级 10 且 `spot_check=1` + 审计 `reservation.declare-mismatch`；other → manual_pending 且 30 分钟规则生效；不传 purposeType → 旧规则行为不变；批次正常分配并展示实际房间密码。
- **新类别 HTTP 冒烟 2/2 通过**：团学会议、学术会议声明提交与分流。
- **昨日功能回归**：自动审核集成 41 项、并发 8 项（20 教师并发 1 成功 + 19×409 + 0×500；教师与批次并发无重叠 approved；并发重复触发批次幂等）、实时边界 6 项全部通过。
- **迁移**：`2026-12-17-purpose-type.sql` 在 MySQL 8.0.44 实跑，重复执行幂等；`mysql-init.sql` 全新初始化通过。

### 3.3 前端

- `tests/purpose-type.test.js` 2/2 通过（五档类别与模板；切换只替换空内容或旧模板、不覆盖自写内容，“其他”清空模板）。
- `npm run check` 结构检查通过。
- **环境限制**：WCC 编译器为 x86 二进制，arm64 沙箱无法执行 `compile-mini` 与 2 个依赖 WCC 渲染的旧测试；对比度测试失败为主干既有问题（未改 `tokens.wxss`）。

### 3.4 OpenSpec

`openspec validate --all --strict` 10/10 通过（含两个新变更及昨日变更）。

## 4. 已知限制与待确认

- 学术会议定为最高档（与班会同级 10 分）是否合理待学院确认——改 `review-rules.json` 的 `priority` 即可，不改代码。
- 模板“xxx部门会议使用”是用户指定的原文，用户需自行替换 xxx；后续可按类别细化默认文案。
- 抽查目前只标记不处理；是否对“声明与文本不符”长期统计并收紧（如惩罚）待学院口径。
- 小程序新增选项与模板的实际渲染需在微信开发者工具/真机确认（同自动审核改造的 follow-up：`@Scheduled` 真实边界触发、WCC 编译需 x86 环境复验亦未变）。
