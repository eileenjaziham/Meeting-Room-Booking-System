const api=require('../../utils/api');
const checkin=require('../../utils/checkin');
function stamp(value){return value?new Date(value+8*3600000).toISOString().replace('T',' ').slice(0,16):'';}
const STAGE_TEXT={photo:'正在打开相机…',location:'正在获取定位…',submit:'正在提交签到…'};
const actions=require('../../utils/reservation-actions');
Page({
 data:{record:null,admin:false,reason:'',cancelReason:'',busy:false,error:'',createdAt:'',reviewedAt:'',cancelledAt:'',cancelDeadline:'',checkinBusy:false,checkinStage:'',checkinAtText:'',checkinDeadlineText:'',photoBusy:false,checkinPhoto:'',checkinPhotoError:''},
 onLoad(q){this.id=q.id;this.setData({admin:q.admin==='1'});},onShow(){return this.load();},
 async load(){try{const record=await api.call(this.data.admin?'admin.reservationDetail':'reservation.detail',{id:this.id});this.setData({record,error:'',createdAt:stamp(record.createdAt),reviewedAt:stamp(record.reviewedAt),cancelledAt:stamp(record.cancelledAt),cancelDeadline:stamp(record.cancelDeadline),checkinAtText:stamp(record.checkinAt),checkinDeadlineText:stamp(record.checkinDeadline)});if(!this.data.admin)await actions.markRead(this.id);else if(record.hasCheckinPhoto)this.loadCheckinPhoto();}catch(e){api.error(this,e);}},
 // 管理端进页就拉签到照片，直接显示缩略图，不用再点“查看签到照片”。
 async loadCheckinPhoto(){
  if(this.data.photoBusy||this.data.checkinPhoto)return;
  this.setData({photoBusy:true,checkinPhotoError:''});
  try{
   const data=await api.call('reservation.checkinPhoto',{id:this.id});
   const photo=String(data&&data.photo||'');
   if(!photo)throw new Error('该预约还没有签到照片');
   this.setData({checkinPhoto:photo});
  }catch(e){this.setData({checkinPhotoError:e.message||'签到照片加载失败'});}
  finally{this.setData({photoBusy:false});}
 },
 reason(e){this.setData({reason:e.detail.value});},cancelReason(e){this.setData({cancelReason:e.detail.value});},
 cancel(){return actions.cancel(this,{id:this.id,admin:this.data.admin,reason:this.data.cancelReason});},
 async checkin(){
  if(this.data.checkinBusy||this.data.admin)return;
  const confirm=await wx.showModal({title:'确认签到',content:'签到需要现场拍照并获取定位，且必须在会议开始后 15 分钟内完成。超过时限未签到，该时段会自动释放给其他人。'});
  if(!confirm.confirm)return;
  this.setData({checkinBusy:true,checkinStage:'正在准备…',error:''});
  try{
   const record=await checkin.submit(this.id,stage=>this.setData({checkinStage:STAGE_TEXT[stage]||'处理中…'}));
   this.setData({record,checkinAtText:stamp(record.checkinAt),checkinDeadlineText:stamp(record.checkinDeadline)});
   wx.showToast({title:'签到成功',icon:'success'});
  }catch(e){api.error(this,e);}
  finally{this.setData({checkinBusy:false,checkinStage:''});}
 },
 async viewPhoto(){
  if(this.data.photoBusy)return;
  this.setData({photoBusy:true});
  try{
   let photo=this.data.checkinPhoto;
   if(!photo){const data=await api.call('reservation.checkinPhoto',{id:this.id});photo=String(data.photo||'');this.setData({checkinPhoto:photo});}
   const base64=String(photo||'').replace(/^data:image\/[a-z]+;base64,/,'');
   const path=wx.env.USER_DATA_PATH+'/checkin-'+Date.now()+'.jpg';
   await new Promise((resolve,reject)=>wx.getFileSystemManager().writeFile({filePath:path,data:base64,encoding:'base64',success:resolve,fail:reject}));
   await new Promise((resolve,reject)=>wx.previewImage({urls:[path],success:resolve,fail:reject}));
  }catch(e){api.error(this,e);}
  finally{this.setData({photoBusy:false});}
 },
 async review(e){if(this.data.busy)return;const decision=e.currentTarget.dataset.decision;if(decision==='reject'&&!this.data.reason.trim()){this.setData({error:'拒绝必须提供原因'});return;}const confirm=await wx.showModal({title:decision==='approve'?'批准申请？':'拒绝申请？',content:'服务端将复核最新状态与业务规则。'});if(!confirm.confirm)return;this.setData({busy:true,error:''});try{await api.call('admin.reviewReservation',{id:this.id,decision,reason:this.data.reason});await this.load();wx.showToast({title:'审核已完成'});}catch(e){api.error(this,e);}finally{this.setData({busy:false});}}
});
