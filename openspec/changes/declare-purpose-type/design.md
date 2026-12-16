## Context
在 `auto-review-and-conflict-allocation`（2026-12-16，已实现）基础上迭代。原说明 §4.1 为“不增加面向用户的会议类型字段”的最小方案（关键词识别，命中率低）；本次按用户确认改为“选项为主 + 轻校验兜底”。

## Grill-me 澄清记录
### 方案决策（用户已确认“按建议来”）
1. **选项为主**：前端三档单选，`class_meeting`（班会，10 分）/ `homework_film`（作业拍摄，5 分）/ `other`（转人工）。默认选中“班会”并预填模板文本。
2. **模板预填**：选班会 → “2024级1班召开班会，讨论班级事务”；选作业拍摄 → “课程小组拍摄作业展示视频”；仅当用途为空或等于另一模板时替换，不覆盖用户自写内容；选其他清空模板。
3. **轻校验不阻塞**：声明类别后，用途文本命中该类别任何信号词（规则文件 `signals`）则正常；完全没有信号词则 `spot_check=1` 并写审计 `reservation.declare-mismatch`，仍进入自动审核批次（不降级、不拒绝）。
4. **兜底**：`purposeType` 缺省（旧客户端、学生补充理由）沿用关键词规则；声明 `other` → `manual_pending`（原因“用户选择其他用途，需人工审核”，仍须提前 30 分钟）。
5. **追责**：声明类别与抽查标记随记录持久化并在管理详情展示；后续可按学院口径对虚假申报走惩罚机制。

### 待人工确认
- 是否对“声明班会但文本不符”的抽查命中率长期统计并收紧（如惩罚）；本期只标记不处理。

## Goals / Non-Goals
- 目标：常见两类申报命中率 100%；声明与文本不符可追溯；旧客户端行为不变。
- 非目标：新增第三类可自动申报场景、用户自定义优先级、前端实时“已识别为”提示（用选项与模板替代）。

## Decisions
- 数据：`reservations` 增 `declared_type VARCHAR(40) NULL`、`spot_check TINYINT NOT NULL DEFAULT 0`（迁移 `2026-12-17-purpose-type.sql`，幂等）。
- 服务：`PurposeClassifier.classify(purpose, declaredType)` 返回 Result 增加 `spotCheck`；声明已知类别时 label/priority 取自规则文件同 code 配置，`rule_version` 记 `<v>-declared`；`other` 与空字符串外的未知声明值按“其他”处理（转人工）。
- 幂等指纹加入 `purposeType`（同 requestId 改选项视为不同内容）。
- API：`reservation.create` 增 `purposeType`（可选）；VO 增 `declaredType`、`spotCheck`。

## Risks / Trade-offs
- 用户会为高优先级一律选班会；靠抽查标记 + 审计 + 后续惩罚约束，与关键词方案防滥用强度相当且可追溯性更好。
- 模板文本可能被原样提交造成千篇一律；属预期（模板就是给最常见场景用的），管理员可结合班级字段核对。

## Migration Plan
1. 执行 `database/migrations/2026-12-17-purpose-type.sql`（并同步 `mysql-init.sql`）；
2. 部署后端；新旧前端兼容（缺省走兜底）。

## Open Questions
无阻塞项。
