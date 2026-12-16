const {test}=require('node:test');const assert=require('node:assert/strict');
const pt=require('../miniprogram/utils/purpose-type');
test('用途类别三档与模板',()=>{
 assert.deepEqual(pt.TYPES.map(x=>x.value),['class_meeting','league_meeting','academic_meeting','homework_film','other']);
 assert.equal(pt.templateOf('class_meeting'),'2024级1班召开班会，讨论班级事务');
 assert.ok(pt.templateOf('homework_film').includes('拍摄'));
 assert.equal(pt.templateOf('league_meeting'),'xxx部门会议使用');
 assert.equal(pt.templateOf('academic_meeting'),'xxx部门会议使用');
 assert.equal(pt.templateOf('other'),'');
});
test('切换类别时只替换空内容或旧模板，不覆盖自写内容',()=>{
 assert.equal(pt.purposeOnSwitch('', 'class_meeting'), pt.templateOf('class_meeting'));
 const old=pt.templateOf('class_meeting');
 assert.equal(pt.purposeOnSwitch(old, 'homework_film'), pt.templateOf('homework_film'));
 assert.equal(pt.purposeOnSwitch(pt.templateOf('homework_film'), 'other'), '');
 assert.equal(pt.purposeOnSwitch('我们课题组周会讨论进度', 'class_meeting'), '我们课题组周会讨论进度');
});
