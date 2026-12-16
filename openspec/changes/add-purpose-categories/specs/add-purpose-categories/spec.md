## Purpose

新增团学会议、学术会议两个可自动审核的用途类别（模板“xxx部门会议使用”），并把分配求解器泛化为支持多档优先级。

## ADDED Requirements

### Requirement: Two new declared purpose categories
系统 SHALL 支持声明 `league_meeting`（团学会议，优先级 8）与 `academic_meeting`（学术会议，优先级 10），与既有类别一样进入待自动审核、参与批次分配；声明与文本无信号词时同样只打抽查标记不阻塞；管理端类别中文名、接口文档同步。前端选项 SHALL 增加两类并预填模板文本“xxx部门会议使用”。

#### Scenario: Declare league or academic meeting
- **WHEN** 学生选择“团学会议”或“学术会议”提交
- **THEN** 申请进入待自动审核，类别分别为团学会议（优先级 8）/ 学术会议（优先级 10），用途预填“xxx部门会议使用”

### Requirement: Priority layering supports multiple tiers
分配求解器 SHALL 按批次中出现的优先级档位（如 10、8、5）降序逐层最大化该档成功数并固定，再进入保留原选/容量适配层；不再把所有低于 10 的优先级合并为同一档。

#### Scenario: Academic beats league, league beats homework film
- **WHEN** 学术会议(10)、团学会议(8)、作业拍摄(5) 三条申请竞争同一房间同一时段
- **THEN** 学术会议获得房间；若只有 团学会议(8) 与 作业拍摄(5) 竞争，则团学会议获得
