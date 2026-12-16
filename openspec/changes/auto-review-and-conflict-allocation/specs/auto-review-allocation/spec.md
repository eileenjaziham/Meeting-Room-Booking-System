## Purpose

把学生预约从逐条人工审核改为每 15 分钟批次自动审核，按借用理由优先级分配房间并允许换房，保证并发下至多一条重叠的已确认预约、每个申请都有明确终态与通知。

## ADDED Requirements

### Requirement: Student submission lead-time with batch eligibility
系统 SHALL 对学生申请同时校验：会议开始时间不早于提交时间加 15 分钟，且下一批次时间加处理缓冲（默认 1 分钟，可配）不晚于会议开始时间；不满足时直接拒绝并告知最早可约时间。提交成功时返回预计审核批次时间。教师预约不受批次约束。

#### Scenario: Too soon to start
- **WHEN** 学生在 10:00 提交 10:14 开始的申请
- **THEN** 服务器拒绝并返回最早可约时间，不生成申请记录

#### Scenario: Missed batch boundary
- **WHEN** 学生在 10:15:10 提交 10:30 开始的申请（下一批 10:30，加缓冲超过开始时间）
- **THEN** 服务器拒绝；若同一时刻提交 10:31 开始的申请则通过并显示预计批次时间 10:30

#### Scenario: Exactly fifteen minutes before a reachable batch
- **WHEN** 学生在 10:01 提交 10:16 开始的申请（下一批 10:15，缓冲后 10:16 不晚于开始）
- **THEN** 接受，状态为待自动审核，返回预计审核时间 10:15

### Requirement: Pending applications do not occupy rooms
系统 SHALL 仅把已确认（approved）的预约视为占用房间；待自动审核与待人工审核申请允许时间重叠共存。学生原选房间已有已确认预约时：同意换房则允许提交并作为偏好等待分配；不同意换房则拒绝提交。

#### Scenario: Two students submit overlapping applications
- **WHEN** 两名学生先后申请同一房间同一时段
- **THEN** 两条申请均进入待自动审核，互不阻塞

#### Scenario: Confirmed booking blocks non-swappable request
- **WHEN** 某时段已有已确认预约，另一学生不同意换房提交重叠申请
- **THEN** 服务器拒绝并提示时段已被预约

#### Scenario: Swappable request over confirmed booking
- **WHEN** 某时段已有已确认预约且学生勾选同意换房
- **THEN** 申请入库等待分配，原选房间仅为偏好

### Requirement: Purpose classification for priority
系统 SHALL 用可维护的规则配置识别借用理由：班会（较高优先级）、作业拍摄或类似课程作业（较低优先级）；含糊、不完整、多义、未见类别或不在范围的申请转待人工审核，不因缺少关键词直接拒绝。识别结果 SHALL 记录类别、优先级与规则版本。

#### Scenario: Clear class meeting
- **WHEN** 理由为“2024 级 1 班召开班会，讨论班级事务”
- **THEN** 识别为班会，高优先级，进入自动分配

#### Scenario: Ambiguous purpose goes manual
- **WHEN** 理由为“开会”或“班会和作业拍摄，具体待定”
- **THEN** 申请转待人工审核并记录转人工原因

### Requirement: Fifteen-minute review batch
系统 SHALL 在每小时 00、15、30、45 分执行审核批次，只处理批次截止瞬间前已入库的待自动审核申请。批次 SHALL 有唯一编号与状态记录，重复触发不得重复分配；开始时间已到或不足处理缓冲的申请标记为未能及时分配。同一房间的处理结果写入 SHALL 与教师直接预约共用数据库防冲突机制，并发下最多一条重叠的已确认预约。

#### Scenario: Batch snapshot boundary
- **WHEN** 批次在 10:15 执行，10:15:01 入库的待自动审核申请
- **THEN** 该申请不参与本批，留待 10:30 批处理

#### Scenario: Duplicate trigger is idempotent
- **WHEN** 同一批次号被触发两次或进程重启后重跑
- **THEN** 不产生重复预约、不重复变更状态

#### Scenario: Teacher confirms before batch runs
- **WHEN** 教师在学生申请所在批次执行前直接确认了同一房间同一时段
- **THEN** 教师预约作为已确认占用，学生对原房间的分配失败并按换房规则尝试其他房间或未分配

### Requirement: Priority-based conflict allocation with room swap
系统 SHALL 在批次内按分层目标分配：先最大化高优先级申请成功数，再最大化低优先级申请成功数，同优先级按提交时间弱偏好保留原选房间。硬约束：每个申请至多一个房间、人数不超过容量、同一房间的确认占用不得重叠（相邻时段不冲突）、不与已确认预约和停用区间冲突、未同意换房仅可分配原选房间。求解设置时限；无可行解或求解异常不得误报成功。

#### Scenario: Class meeting wins over homework shooting
- **WHEN** 两条申请竞争同一房间同一时段，一条班会一条作业拍摄
- **THEN** 班会获得原选房间；作业拍摄若同意换房且有空闲合适房间则换房成功，否则标记未分配并说明原因

#### Scenario: Adjacent time slots are not conflicting
- **WHEN** 两条申请分别为 14:00—15:00 与 15:00—16:00 同一房间
- **THEN** 两条均可确认

#### Scenario: Capacity excludes room
- **WHEN** 替代房间容量小于申请人数
- **THEN** 该房间不作为候选，申请可能未分配

### Requirement: Application states and results
系统 SHALL 支持状态：待自动审核、待人工审核、预约成功、未分配、未能及时审核/分配及既有终态；每个申请结果 SHALL 产生本人站内通知，通知失败不影响分配结果。预约成功仅在实际房间确认后展示密码，换房后使用实际分配房间的密码。

#### Scenario: Swap result shows actual room
- **WHEN** 学生同意换房后被分配到 7081（原选 7060）
- **THEN** 结果、详情与密码均为 7081，并标注发生了换房

#### Scenario: Unassigned explanation
- **WHEN** 本轮无符合条件房间
- **THEN** 状态为未分配，通知含原因与换时间/联系管理员建议

### Requirement: Manual review with supplement and cutoff
系统 SHALL 允许授权管理员对待人工审核申请：批准、拒绝、指定其他房间或要求补充理由（补充后重新进入下一轮自动审核）。待人工审核不占用房间；距开始前 30 分钟（可配）仍未处理自动转未能及时审核并通知；管理员不能确认已开始的预约；批准前在房间锁内复核冲突与容量。

#### Scenario: Supplement then auto batch
- **WHEN** 管理员要求学生补充具体理由，学生补充后
- **THEN** 申请回到待自动审核，按下一轮批次重新分类与分配

#### Scenario: Manual request times out
- **WHEN** 开始前 30 分钟申请仍待人工审核
- **THEN** 自动转未能及时审核并通知用户

### Requirement: Withdraw pending application
系统 SHALL 允许申请人随时撤回待自动审核或待人工审核的申请；撤回与批次并发时以事务内状态为准，已撤回申请不得被确认。已确认预约的取消仍沿用至少提前 5 小时的规则。

#### Scenario: Withdraw during batch processing
- **WHEN** 用户在批次处理该申请的同一时刻撤回
- **THEN** 最终状态为已取消或其中之一明确成立，不会出现既已取消又预约成功

### Requirement: Three-state room schedule
公开日程 SHALL 区分已确认占用、存在待审核申请与空闲三态，且不泄露申请人身份信息；三种状态的学生均可继续提交申请。

#### Scenario: Slot with only pending applications
- **WHEN** 某时段无已确认预约但有待审核申请
- **THEN** 日程显示“待审核申请”标记，其他学生仍可提交
