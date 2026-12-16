## Purpose

学生提交预约时以三档单选（班会 / 作业拍摄 / 其他）声明用途类别，后端以声明为主决定自动化分流与优先级；声明与用途文本明显不符时打抽查标记但不阻塞；未声明或补充理由沿用关键词规则兜底。

## ADDED Requirements

### Requirement: Declared purpose type drives routing and priority
系统 SHALL 接受学生提交时的用途类别声明 `purposeType`：`class_meeting`（班会，高优先级）、`homework_film`（作业拍摄，低优先级）进入待自动审核并按对应优先级参与批次分配；`other` 或其他未知值转待人工审核并记录原因。声明类别 SHALL 随申请持久化并返回给管理员。

#### Scenario: Declared class meeting without verbose text
- **WHEN** 学生选择“班会”并提交用途“班会”
- **THEN** 申请进入待自动审核，类别为班会、优先级 10（不再因描述不够具体转人工）

#### Scenario: Other goes manual with 30-minute rule
- **WHEN** 学生选择“其他（转人工审核）”并提交
- **THEN** 申请进入待人工审核，须至少提前 30 分钟，转人工原因说明用户选择了其他用途

### Requirement: Light consistency check with spot-check flag
声明已知类别后，若用途文本完全不含该类别任何信号词，系统 SHALL 标记 `spot_check=1` 并记录审计 `reservation.declare-mismatch`，**不阻塞**自动审核流程（不降级、不拒绝）。信号词按类别配置在规则文件。

#### Scenario: Declaration contradicts text
- **WHEN** 学生选择“班会”但用途写“随便写点什么”
- **THEN** 仍进入待自动审核（优先级 10），记录 spot_check=1 与管理端可见的抽查提示

#### Scenario: Declaration consistent with text
- **WHEN** 学生选择“班会”并提交含“班会/级/召开”等词或模板预填文本
- **THEN** 正常自动审核，spot_check=0

### Requirement: Legacy fallback without declaration
未传 `purposeType`（旧版客户端、学生补充理由）时系统 SHALL 继续使用现有关键词识别规则（v1）分类；声明类别与模板预填不改变教师直订路径。

#### Scenario: Old client submits keywords
- **WHEN** 不传 `purposeType` 提交“2024 级 1 班召开班会，讨论班级事务”
- **THEN** 与改造前一致：识别为班会进入待自动审核

### Requirement: Frontend offers options with template prefill
小程序预约表单 SHALL 提供三档单选并展示各档审核预期；选“班会/作业拍摄”时自动预填模板用途文本（仅当原内容为空或为另一模板时替换，不覆盖自写内容，选“其他”清空模板）；声明类别随提交一并发送。管理端详情 SHALL 展示声明类别与抽查标记。

#### Scenario: Switch purpose type
- **WHEN** 用户在未自写内容时在“班会”和“作业拍摄”间切换
- **THEN** 用途文本在对应模板间替换；选择“其他”后模板清空并提示转人工审核
