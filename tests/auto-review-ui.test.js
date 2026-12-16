const {test}=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');const vm=require('node:vm');
const avail=require('../miniprogram/utils/availability');

test('待审核申请不占用时段：不阻塞选择、不构成冲突，仅提示',()=>{
 const occ=[{start:'09:00',end:'10:00',label:'待审核'},{start:'11:00',end:'12:00',label:'已占用'}];
 assert.equal(avail.overlap(occ,'09:30','09:45'),undefined);
 assert.equal(avail.overlap(occ,'11:30','11:45').label,'已占用');
 assert.equal(avail.pendingOverlap(occ,'09:30','09:45').length,1);
 assert.equal(avail.pendingOverlap(occ,'13:00','14:00').length,0);
 const day='2035-01-02',now=Date.parse('2035-01-01T07:00:00+08:00');
 const result=avail.choices(occ,day,now,'09:30','10:30');
 assert.ok(result.startOptions.includes('09:00'));
 assert.ok(result.startOptions.includes('10:00'));
 assert.ok(!result.startOptions.includes('11:00'));
});

test('状态标签包含自动审核新状态文案',()=>{
 const src=fs.readFileSync('miniprogram/components/status-tag/index.js','utf8');
 let def;vm.runInNewContext(src,{Component:d=>{def=d;}});
 const get=status=>{let out;def.properties.status.observer.call({setData:v=>{out=v;}},status);return out.fallbackLabel;};
 assert.equal(get('auto_pending'),'待自动审核');
 assert.equal(get('manual_pending'),'待人工审核');
 assert.equal(get('unassigned'),'未分配');
 assert.equal(get('timely_missed'),'未能及时审核');
 assert.equal(get('approved'),'预约成功');
});

test('日程条：待审核段落带 pending 标记，选中时段忽略待审核类占用',()=>{
 const src=fs.readFileSync('miniprogram/components/schedule-bar/index.js','utf8');
 let def;vm.runInNewContext(src,{Component:d=>{def=d;}});
 const data={};
 const ctx={data,setData(v){Object.assign(data,v);},updateSelection(){def.methods.updateSelection.call(ctx);}};
 const occupied=[{start:'09:00',end:'10:00',label:'待审核'},{start:'10:00',end:'10:30',label:'已占用'}];
 data.occupied=occupied;
 def.properties.occupied.observer.call(ctx,occupied);
 assert.equal(data.segments.find(s=>s.start==='09:00').pending,true);
 assert.equal(data.segments.find(s=>s.start==='10:00').pending,false);
 data.selectedStart='09:15';data.selectedEnd='09:45';
 def.methods.updateSelection.call(ctx);
 assert.ok(data.selected,'与待审核重叠的选中应视为合法');
 data.selectedStart='10:00';data.selectedEnd='10:30';
 def.methods.updateSelection.call(ctx);
 assert.equal(data.selected,null,'与已占用重叠的选中仍不合法');
});
