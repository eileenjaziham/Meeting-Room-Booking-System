// 会议签到独立入口：把「当前可签到」的会议直接列出来，不必先进预约详情页去找按钮。
// 只做展示与签到动作，规则校验（窗口、距离、本人）全部由后端负责。
const api = require('../../utils/api');
const checkin = require('../../utils/checkin');

const STAGE_TEXT = { photo: '正在打开相机…', location: '正在获取定位…', submit: '正在提交签到…' };

/** 时间戳转北京时间文本，与详情页保持一致（先加 8 小时再按 UTC 格式化）。 */
function stamp(value) { return value ? new Date(value + 8 * 3600000).toISOString().replace('T', ' ').slice(0, 16) : ''; }

/** 剩余分钟向上取整，避免只剩几十秒时显示「剩余 0 分钟」却还能签到。 */
function remainText(deadline, now) { const left = Math.max(0, Math.ceil((deadline - now) / 60000)); return left + ' 分钟'; }

Page({
  data: { ready: [], done: [], loading: false, error: '', busyId: '', stage: '', now: Date.now() },

  onShow() { this.startTick(); return this.load(); },
  onHide() { this.stopTick(); },
  onUnload() { this.stopTick(); },

  // 每 30 秒刷新一次倒计时，页面停留久了剩余时间不会停住。
  startTick() { this.stopTick(); if (typeof setInterval === 'function') this.timer = setInterval(() => this.setData({ now: Date.now() }), 30000); },
  stopTick() { if (this.timer !== undefined && typeof clearInterval === 'function') clearInterval(this.timer); this.timer = undefined; },

  async onPullDownRefresh() { try { await this.load(); } finally { wx.stopPullDownRefresh(); } },

  async load() {
    this.setData({ loading: true, error: '' });
    try {
      const records = await api.call('reservation.mine', { status: '', date: '' });
      const now = Date.now();
      const live = (records || []).filter(x => x.status === 'approved');
      const ready = live.filter(x => x.canCheckin).map(x => ({ ...x, deadlineText: stamp(x.checkinDeadline), remainText: remainText(x.checkinDeadline, now) }));
      const done = live.filter(x => x.checkinAt).map(x => ({ ...x, checkinText: stamp(x.checkinAt) }));
      this.setData({ ready, done, now, loading: false });
    } catch (e) {
      api.error(this, e);
    }
  },

  async sign(e) {
    const id = e.currentTarget.dataset.id;
    if (!id || this.data.busyId) return;
    const confirm = await wx.showModal({ title: '确认签到', content: '签到需要现场拍照并获取定位，且必须在会议开始后 15 分钟内完成。超过时限未签到，该时段会自动释放给其他人。' });
    if (!confirm.confirm) return;
    this.setData({ busyId: id, stage: '正在准备…', error: '' });
    try {
      await checkin.submit(id, stage => this.setData({ stage: STAGE_TEXT[stage] || '处理中…' }));
      wx.showToast({ title: '签到成功', icon: 'success' });
      await this.load();
    } catch (err) {
      api.error(this, err);
    } finally {
      this.setData({ busyId: '', stage: '' });
    }
  },

  open(e) { const id = e.currentTarget.dataset.id; if (id) wx.navigateTo({ url: '/pages/reservation/index?id=' + id }); }
});
