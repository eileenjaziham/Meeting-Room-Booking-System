// 用途类别选项与模板（2026-12-17 声明式自动审核）。
// 选项值即 reservation.create 的 purposeType：backend 以声明为主决定分流与优先级；
// 选班会/作业拍摄时预填模板文本（仅当原内容为空或为另一模板时替换，不覆盖自写内容）。
const TYPES = [
  { value: 'class_meeting', label: '班会', priority: 10, template: '2024级1班召开班会，讨论班级事务' },
  { value: 'league_meeting', label: '团学会议', priority: 8, template: 'xxx部门会议使用' },
  { value: 'academic_meeting', label: '学术会议', priority: 10, template: 'xxx部门会议使用' },
  { value: 'homework_film', label: '作业拍摄', priority: 5, template: '课程小组拍摄作业展示视频' },
  { value: 'other', label: '其他（转人工审核）', priority: null, template: '' }
];

function templateOf(value) {
  const type = TYPES.find(item => item.value === value);
  return type ? type.template : '';
}

function isTemplateText(text) {
  return TYPES.some(item => item.template && item.template === text);
}

// 切换类别时的用途文本策略：空或等于某个模板才替换，用户自写内容保留。
function purposeOnSwitch(current, newType) {
  const text = String(current || '');
  if (!text.trim() || isTemplateText(text)) return templateOf(newType);
  return text;
}

function infoOf(value) {
  return TYPES.find(item => item.value === value) || TYPES[0];
}

module.exports = { TYPES, templateOf, purposeOnSwitch, infoOf };
