const api = require('../../utils/api');
const dates = require('../../utils/date');
const availability = require('../../utils/availability');
const purposeType = require('../../utils/purpose-type');
// 下一个 15 分钟整点的北京时间 HH:mm，用于提示预计自动审核时间。
function nextBatchClock(){const ms=Date.now();const step=15*60000;return new Date(ms-ms%step+step+8*3600000).toISOString().slice(11,16);}
Page({
  data: { roomId:'', date:'', dateLabel:'', start:'', end:'', purpose:'', responsibleTeacher:'', borrowerName:'', attendees:'', phone:'', notes:'', user:null, loading:true, ready:false, busy:false, error:'', capacity:null, occupied:[], slotConflict:false,fieldErrors:{},focusField:'', acceptSwap:false, nextBatchText:'', pendingCount:0, purposeType:'', purposeTypes: purposeType.TYPES },
  onLoad(query) {
    this.unloaded=false;
    if(!query||!query.roomId||!query.date||!query.start||!query.end){this.update({loading:false,error:'预约信息不完整，请重新选择会议室与时间。'});return;}
    this.update({roomId:query.roomId,date:query.date,dateLabel:dates.label(query.date),start:query.start,end:query.end});
    return this.load();
  },
  onUnload() { this.unloaded=true; },
  update(values) { if(!this.unloaded)this.setData(values); },
  async load() {
    this.update({loading:true,ready:false,error:''});
    try {
      const {user}=await api.me(); if(this.unloaded)return;
      const pt = user.identityType === 'teacher' ? '' : (this.data.purposeType || 'class_meeting');
      const seeded = pt && !String(this.data.purpose || '').trim() ? purposeType.templateOf(pt) : this.data.purpose;
      this.update({user, nextBatchText:nextBatchClock(), purposeType: pt, purpose: seeded});
      const room=await api.call('rooms.detail',{roomId:this.data.roomId,date:this.data.date});if(this.unloaded)return;
      this.update({phone:this.data.phone||user.phone,borrowerName:this.data.borrowerName||user.name,responsibleTeacher:this.data.responsibleTeacher||(user.identityType==='teacher'?user.name:''),capacity:room.capacity,ready:true});
      this.restore();
      this.availability(room);
    } catch(e) { if(e.code!=='UNAUTHENTICATED')this.update({error:e.message||'资料加载失败，请重试'}); }
    finally { this.update({loading:false}); }
  },
  field(e) { const key=e.detail.field||e.currentTarget.dataset.field;if(!['purpose','responsibleTeacher','borrowerName','attendees','phone','notes'].includes(key))return;this.update({[key]:String(e.detail.value),fieldErrors:{...this.data.fieldErrors,[key]:''},error:''});this.saveDraft(); },
  fieldMessage(key,value){
    const labels={responsibleTeacher:'负责老师',borrowerName:'借用人',purpose:'使用用途'};
    if(labels[key]&&!String(value||'').trim())return '请填写'+labels[key];
    if(key==='attendees'){const count=Number(value);if(!Number.isSafeInteger(count)||count<=0)return '预计人数须为正整数';if(this.data.capacity!==null&&count>this.data.capacity)return '人数超过会议室容量 '+this.data.capacity+' 人';}
    if(key==='phone'&&!/^1[3-9]\d{9}$/.test(value))return '请填写中国大陆11位手机号';return '';
  },
  blur(e){const key=e.detail.field;if(!key)return;this.update({fieldErrors:{...this.data.fieldErrors,[key]:this.fieldMessage(key,e.detail.value)},focusField:this.data.focusField===key?'':this.data.focusField});},
  reportField(key,message){this.update({fieldErrors:{...this.data.fieldErrors,[key]:message},focusField:key,error:message});},
  payload() { const d=this.data;return {roomId:d.roomId,date:d.date,start:d.start,end:d.end,purpose:d.purpose,responsibleTeacher:d.responsibleTeacher,borrowerName:d.borrowerName,attendees:Number(d.attendees),phone:d.phone,notes:d.notes,acceptSwap:!!d.acceptSwap,purposeType:d.purposeType||undefined}; },
  saveDraft() { if(this.data.user)wx.setStorageSync('bookingDraft:'+this.data.user.id,this.payload()); },
  sameSlot(p) { return p&&['roomId','date','start','end'].every(key=>p[key]===this.data[key]); },
  toggleSwap() { this.update({acceptSwap:!this.data.acceptSwap, error:''}); this.saveDraft(); },
  pickType(e) { const value=e.currentTarget.dataset.value;if(!value||value===this.data.purposeType)return;const purpose=purposeType.purposeOnSwitch(this.data.purpose,value);this.update({purposeType:value,purpose,error:''});this.saveDraft(); },
  restore() {
    const user=this.data.user;if(!user)return;
    const pending=wx.getStorageSync('pendingSubmission');
    const draft=pending&&pending.userId===user.id&&this.sameSlot(pending.payload)?pending.payload:wx.getStorageSync('bookingDraft:'+user.id);
    if(this.sameSlot(draft))this.update({purpose:draft.purpose||'',responsibleTeacher:draft.responsibleTeacher||'',borrowerName:draft.borrowerName||user.name,attendees:draft.attendees?String(draft.attendees):'',phone:draft.phone||user.phone,notes:draft.notes||'',acceptSwap:!!(draft.acceptSwap),purposeType:draft.purposeType||this.data.purposeType});
  },
  login() { this.saveDraft();api.requireLogin(); },
  availability(room) {
    const conflict=availability.overlap(room.occupied,this.data.start,this.data.end);
    this.update({occupied:room.occupied,slotConflict:!!conflict,pendingCount:availability.pendingOverlap(room.occupied,this.data.start,this.data.end).length});
    return conflict;
  },
  changeTime() { this.saveDraft();wx.redirectTo({url:'/pages/room/index?id='+this.data.roomId+'&date='+this.data.date}); },
  async submit() {
    if(this.data.busy)return;
    if(!this.data.user){this.login();return;}
    if(!this.data.ready){await this.load();if(!this.data.ready)return;}
    const payload=this.payload();
    for(const key of ['responsibleTeacher','borrowerName','purpose','attendees','phone']){const message=this.fieldMessage(key,payload[key]);if(message){this.reportField(key,message);return;}}
    const old=wx.getStorageSync('pendingSubmission');
    const same=old&&old.userId===this.data.user.id&&JSON.stringify(old.payload)===JSON.stringify(payload);
    const requestId=same?old.requestId:'mp-'+Date.now()+'-'+Math.random().toString(36).slice(2);
    this.saveDraft();wx.setStorageSync('pendingSubmission',{userId:this.data.user.id,payload,requestId});this.update({busy:true,error:''});
    try {
      // 重试同一请求时交给服务器幂等处理，避免把已成功但响应丢失的本人预约误判为冲突。
      if(!same){
        const room=await api.call('rooms.detail',{roomId:payload.roomId,date:payload.date});
        const conflict=this.availability(room);
        const student=this.data.user.identityType!=='teacher';
        // 学生同意换房时，原选房间被已确认预约占用也允许提交（服务器按批次改派其他合适会议室）
        if(conflict&&!(student&&payload.acceptSwap)){this.update({error:availability.message(conflict)+(student?'；如可接受改派其他会议室，请勾选「同意换房」后重新提交':'')});wx.removeStorageSync('pendingSubmission');return;}
      }
      const result=await api.call('reservation.create',{...payload,requestId});
      wx.removeStorageSync('pendingSubmission');wx.removeStorageSync('bookingDraft:'+this.data.user.id);
      if(!this.unloaded)wx.redirectTo({url:'/pages/result/index?id='+result.id});
    } catch(e) {
      if(e.code!=='UNAUTHENTICATED')this.update({error:e.message||'提交失败，请重试'});
      if(['CONFLICT','ROOM_UNAVAILABLE'].includes(e.code)){
        wx.removeStorageSync('pendingSubmission');
        try{this.availability(await api.call('rooms.detail',{roomId:payload.roomId,date:payload.date}));}catch(refreshError){/* 保留服务器返回的冲突信息，允许再次重试。 */}
      }
    }
    finally { this.update({busy:false}); }
  }
});
