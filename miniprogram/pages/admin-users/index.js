const api = require('../../utils/api');
const policy = require('../../booking-policy');
const limits = policy.punishment || { minDays: 7, maxDays: 180 };

const verificationText = { approved: '已核验', pending: '待审核', rejected: '已驳回', unsubmitted: '未提交' };

function decorate(user) {
  const text = verificationText[user.verification] || '未提交';
  if (user.punishment) return { ...user, verificationText: text, badge: 'rejected', badgeText: '限制中' };
  return { ...user, verificationText: text, badge: user.verification === 'approved' ? 'approved' : 'pending', badgeText: user.verification === 'approved' ? '正常' : text };
}

Page({
  data: {
    users: [], keyword: '', loading: false, busy: false, error: '',
    selected: null, days: 30, reason: '',
    minDays: limits.minDays, maxDays: limits.maxDays,
    presets: [{ value: 7, label: '1 周' }, { value: 30, label: '1 个月' }, { value: 90, label: '3 个月' }, { value: 180, label: '6 个月' }]
  },

  onShow() { this.load(); },

  async load() {
    const sequence = this.sequence = (this.sequence || 0) + 1;
    this.setData({ loading: true, error: '' });
    try {
      const users = await api.call('admin.users', { keyword: this.data.keyword });
      if (sequence !== this.sequence) return;
      const list = users.map(decorate);
      const current = this.data.selected && list.find(x => x.id === this.data.selected.id);
      this.setData({ users: list, loading: false, selected: current || null });
    } catch (e) {
      if (sequence === this.sequence) api.error(this, e);
    }
  },

  keyword(e) { this.setData({ keyword: e.detail.value }); },
  search() { this.load(); },
  preset(e) { this.setData({ days: Number(e.currentTarget.dataset.value) }); },
  days(e) { this.setData({ days: e.detail.value }); },
  reason(e) { this.setData({ reason: e.detail.value }); },
  cancel() { this.setData({ selected: null, reason: '' }); },

  select(e) {
    const user = this.data.users.find(x => x.id === e.currentTarget.dataset.id);
    if (!user) return;
    this.setData({ selected: user, reason: '', days: user.punishment ? user.punishment.days : 30, error: '' });
  },

  async submit() {
    if (this.data.busy || !this.data.selected) return;
    const days = Number(this.data.days);
    if (!Number.isInteger(days) || days < limits.minDays || days > limits.maxDays) {
      this.setData({ error: '限制天数须为 ' + limits.minDays + '—' + limits.maxDays + ' 之间的整数' });
      return;
    }
    if (!this.data.reason.trim()) { this.setData({ error: '请填写限制原因' }); return; }
    const name = this.data.selected.name || '该用户';
    const answer = await wx.showModal({ title: '确认施加限制？', content: name + ' 将在 ' + days + ' 天内不能新建预约，并会收到站内通知。' });
    if (!answer.confirm) return;
    this.setData({ busy: true, error: '' });
    try {
      await api.call('admin.punish', { userId: this.data.selected.id, days, reason: this.data.reason });
      this.setData({ selected: null, reason: '' });
      await this.load();
      wx.showToast({ title: '已施加限制' });
    } catch (e) { api.error(this, e); }
    finally { this.setData({ busy: false }); }
  },

  async unpunish() {
    if (this.data.busy || !this.data.selected || !this.data.selected.punishment) return;
    if (!this.data.reason.trim()) { this.setData({ error: '请填写解除原因' }); return; }
    const name = this.data.selected.name || '该用户';
    const answer = await wx.showModal({ title: '确认提前解除？', content: name + ' 将立即恢复预约权限，并会收到站内通知。' });
    if (!answer.confirm) return;
    this.setData({ busy: true, error: '' });
    try {
      await api.call('admin.unpunish', { id: this.data.selected.punishment.id, reason: this.data.reason });
      this.setData({ selected: null, reason: '' });
      await this.load();
      wx.showToast({ title: '已解除限制' });
    } catch (e) { api.error(this, e); }
    finally { this.setData({ busy: false }); }
  }
});
