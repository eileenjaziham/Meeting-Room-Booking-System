# Tasks
- [x] 1.1 `review-rules.json` 新增 `league_meeting`(8)/`academic_meeting`(10)（含 allOf/needAny/signals）；`BizLabels` 类别中文名。
- [x] 1.2 `OrToolsAllocationSolver` 分层泛化为按优先级档位逐层最大化；单测覆盖 10>8>5。
- [x] 1.3 声明路径单测（团学 8 / 学术 10）与多档优先级求解单测通过（后端 9 项）；HTTP 冒烟 2/2 通过。
- [x] 1.4 全部完成：前端单测 2/2、`npm run check` 结构检查通过（WCC 编译受 arm64 沙箱限制不变）；openspec validate --all 10/10 通过。
