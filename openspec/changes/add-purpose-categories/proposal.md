# Proposal

## Why
在 `declare-purpose-type`（三档单选：班会/作业拍摄/其他）基础上，学生常见的团学会议、学术会议仍需落到“其他”转人工，自动审核覆盖不足。新增两类可申报类别并统一使用“xxx部门会议使用”用途模板。

## What Changes
- 用途类别单选新增：团学会议（中优先级 8）、学术会议（高优先级 10，与班会同级）；两者自动预填模板文本“xxx部门会议使用”。
- `review-rules.json` 新增 `league_meeting` / `academic_meeting` 两类（声明路径 + 关键词兜底路径的 allOf/needAny/signals 一并补齐）。
- 分配求解器优先级分层由“二元高/低”泛化为按优先级档位逐层最大化（支持 10 / 8 / 5 多档）。
- 管理端类别中文名、接口文档、测试用例同步。

## Capabilities
### New Capabilities
- `add-purpose-categories`: 新增团学会议 / 学术会议两类可自动审核的用途类别与多档优先级分配。
### Modified Capabilities
无。

## Impact
后端：review-rules.json、BizLabels、OrToolsAllocationSolver 分层逻辑、单测；小程序 purpose-type.js 选项与模板、booking 提示文案、前端单测；docs/api.md。
