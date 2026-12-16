# Proposal

## Why
关键词识别自由文本命中率低：写“班会”要附带“级/召开/讨论”等词才算完整、“拍摄”单写直接转人工，用户随手措辞就掉进人工审核，自动审核形同虚设。改为“用户声明类别为主 + 轻校验兜底”的中间形态，既消除命中率问题，又不放弃现有信息与追责手段。

## What Changes
- 学生提交表单增加单选：班会（高优先级）/ 作业拍摄（课程作业，低优先级）/ 其他（转人工审核）；选前两项时用途输入框自动预填模板文本。
- 后端接收 `purposeType` 声明：声明为已知类别即按该类别与优先级处理（`auto_pending`）；声明与用途文本完全看不出该类别痕迹时打“需抽查”标记（不阻塞自动审核，写入审计日志）。
- 声明“其他”直接转 `manual_pending`；未传 `purposeType`（旧客户端/补充理由）继续走现有 `PurposeClassifier` 关键词规则兜底。
- 管理端详情展示“声明类别与文本不一致，需抽查”标记。

## Capabilities
### New Capabilities
- `declare-purpose-type`: 学生自报用途类别的自动审核分流、抽查标记与旧规则兜底。
### Modified Capabilities
无。

## Impact
后端：迁移（declared_type/spot_check 列）、DTO/实体/VO、Classifier、创建/补充流程、审计；小程序：booking 表单选择器与模板预填、管理详情提示；测试与文档。
