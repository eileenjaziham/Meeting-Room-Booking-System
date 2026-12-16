// 把 shared/booking-policy.json（唯一的预约规则源）同步为小程序可直接 require 的 JS 模块。
// 小程序不能 require JSON，因此规则以 JS 形式落在 miniprogram/booking-policy.js。
const fs=require('node:fs');
const path=require('node:path');
const root=path.resolve(__dirname,'..');
const policy=JSON.parse(fs.readFileSync(path.join(root,'shared/booking-policy.json'),'utf8'));
const target=path.join(root,'miniprogram','booking-policy.js');
fs.writeFileSync(target,'// 由shared/booking-policy.json生成；运行 npm run policy:sync 同步，请勿手工编辑。\nmodule.exports = '+JSON.stringify(policy,null,2)+';\n');
console.log('预约规则已同步：'+target);
