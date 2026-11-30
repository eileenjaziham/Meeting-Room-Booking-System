const { test, before, after, beforeEach } = require('node:test');
const assert = require('node:assert/strict');
const { openDatabase } = require('../server/db');
const { createService } = require('../server/service');
const { seed } = require('../server/seed');

let db, api, now;
before(async () => { db = await openDatabase({ driver: 'pglite', path: 'memory://' }); await seed(db, { demo: true }); api = createService(db, { clock: () => now }); });
after(async () => { await db.close(); });
beforeEach(async () => {
  now = Date.parse('2030-06-01T07:00:00+08:00');
  await db.transact(s => {
    s.punishments = [];
    s.notifications = s.notifications.filter(x => !String(x.type).startsWith('punishment'));
    s.audit = s.audit.filter(x => !String(x.operation).startsWith('punishment'));
    for (const r of s.reservations) if (['pending', 'approved'].includes(r.status)) r.status = 'cancelled';
  });
});

let sequence = 0;
const payload = (extra = {}) => ({ roomId: '7081', date: '2030-06-01', start: '14:00', end: '15:00', purpose: '测试用途', responsibleTeacher: '测试负责老师', borrowerName: '测试借用人', attendees: 8, phone: '13800000001', notes: '', requestId: 'punish-' + (++sequence), ...extra });
const call = (id, action, data = {}) => api.execute('demo-' + id, action, data);
const rejected = (promise, code) => assert.rejects(promise, e => e.code === code);
const punish = (userId, days, reason = '占而不用') => call('admin', 'admin.punish', { userId, days, reason });

test('时长边界：6 天与 181 天拒绝，7 天与 180 天通过', async () => {
  await rejected(punish('demo-student', 6), 'VALIDATION');
  await rejected(punish('demo-student', 181), 'VALIDATION');
  await rejected(punish('demo-student', 7.5), 'VALIDATION');
  await rejected(punish('demo-student', 'abc'), 'VALIDATION');
  await rejected(punish('demo-student', undefined), 'VALIDATION');
  const week = await punish('demo-student', 7);
  assert.equal(week.days, 7);
  assert.equal(week.endAt - week.startAt, 7 * 86400000);
  await call('admin', 'admin.unpunish', { id: week.id, reason: '测试结束' });
  const half = await punish('demo-student', 180);
  assert.equal(half.days, 180);
  assert.equal(half.endDate, '2030-11-28');
});

test('原因必填，非管理员不能操作，不能限制自己', async () => {
  await rejected(call('admin', 'admin.punish', { userId: 'demo-student', days: 30, reason: ' ' }), 'VALIDATION');
  await rejected(call('student', 'admin.punish', { userId: 'demo-teacher', days: 30, reason: '越权' }), 'FORBIDDEN');
  await rejected(call('student', 'admin.users', {}), 'FORBIDDEN');
  await rejected(punish('demo-nobody', 30), 'NOT_FOUND');
  await rejected(punish('demo-admin', 30), 'VALIDATION');
});

test('限制期间不能新建预约，取消与意见反馈不受影响', async () => {
  const kept = await call('student', 'reservation.create', payload());
  await punish('demo-student', 14, '占而不用');
  await rejected(call('student', 'reservation.create', payload()), 'RESTRICTED');
  await call('student', 'reservation.cancel', { id: kept.id });
  const feedback = await call('student', 'feedback.submit', { category: 'other', content: '申请复议', requestId: 'punish-feedback-1' });
  assert.equal(feedback.status, 'pending');
});

test('限制只作用于本人，教师和其他学生不受影响', async () => {
  await punish('demo-student', 30);
  assert.equal((await call('teacher', 'reservation.create', payload())).status, 'approved');
  assert.equal((await call('student2', 'reservation.create', payload({ roomId: '7091' }))).status, 'pending');
});

test('me 返回限制状态，解除后恢复预约能力', async () => {
  const row = await punish('demo-student', 30, '多次超时占用');
  const me = await call('student', 'me');
  assert.equal(me.restriction.id, row.id);
  assert.equal(me.restriction.active, true);
  assert.equal(me.restriction.remainingDays, 30);
  assert.equal(me.restriction.reason, '多次超时占用');
  await call('admin', 'admin.unpunish', { id: row.id, reason: '已说明情况' });
  assert.equal((await call('student', 'me')).restriction, null);
  assert.equal((await call('student', 'reservation.create', payload())).status, 'pending');
});

test('已有生效限制时不能重复施加，解除后不可重复解除', async () => {
  const first = await punish('demo-student', 30);
  await rejected(punish('demo-student', 60), 'STATE');
  await call('admin', 'admin.unpunish', { id: first.id, reason: '提前解除' });
  await rejected(call('admin', 'admin.unpunish', { id: first.id, reason: '重复解除' }), 'STATE');
  assert.equal((await punish('demo-student', 60)).days, 60);
});

test('到期自动失效，不需要定时任务', async () => {
  const row = await punish('demo-student', 7);
  now = row.endAt;
  assert.equal((await call('student', 'me')).restriction, null);
  assert.equal((await call('student', 'reservation.create', payload({ date: '2030-06-08' }))).status, 'pending');
  await rejected(call('admin', 'admin.unpunish', { id: row.id, reason: '已到期' }), 'STATE');
});

test('施加与解除各产生一条通知和一条审计', async () => {
  const row = await punish('demo-student', 21, '损坏设备');
  const notices = await call('student', 'notification.mine');
  const created = notices.filter(x => x.type === 'punishment-created');
  assert.equal(created.length, 1);
  assert.match(created[0].content, /21 天/);
  assert.match(created[0].content, /损坏设备/);
  assert.equal(created[0].reservationId, null);
  await call('admin', 'admin.unpunish', { id: row.id, reason: '已照价赔偿' });
  const released = (await call('student', 'notification.mine')).filter(x => x.type === 'punishment-released');
  assert.equal(released.length, 1);
  assert.match(released[0].content, /已照价赔偿/);
  await db.transact(s => {
    assert.equal(s.audit.filter(x => x.operation === 'punishment.create').length, 1);
    assert.equal(s.audit.filter(x => x.operation === 'punishment.release').length, 1);
  });
});

test('管理员用户列表把受限用户排在前面并带出限制详情', async () => {
  await punish('demo-student', 30, '占而不用');
  const users = await call('admin', 'admin.users');
  assert.equal(users[0].id, 'demo-student');
  assert.equal(users[0].punishment.active, true);
  assert.equal(users[0].punishment.days, 30);
  assert.equal(users[0].history.length, 1);
  const teacher = users.find(x => x.id === 'demo-teacher');
  assert.equal(teacher.punishment, null);
  assert.equal(teacher.history.length, 0);
  assert.equal(users.find(x => x.id === 'demo-admin').isAdmin, true);
});

test('按姓名或学工号筛选用户', async () => {
  const all = await call('admin', 'admin.users');
  const target = all.find(x => x.studentNo);
  const hit = await call('admin', 'admin.users', { keyword: target.studentNo });
  assert.equal(hit.length, 1);
  assert.equal(hit[0].id, target.id);
});
