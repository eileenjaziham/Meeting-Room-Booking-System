'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { createLockQueue } = require('../server/db');

const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

test('不同锁键并行，同一锁键严格串行', async () => {
  const acquire = createLockQueue();
  const order = [];
  const record = async (key, name) => {
    const release = await acquire(key);
    order.push('start:' + name);
    await sleep(30);
    order.push('end:' + name);
    release();
  };

  // 两个不同会议室各用一把锁，应当交叉执行，谁也不等谁。
  await Promise.all([record('room:A', 'A1'), record('room:B', 'B1')]);
  assert.deepEqual(order.slice(0, 2).sort(), ['start:A1', 'start:B1'], '不同房间的开始时间应重叠');

  // 同一个会议室必须排队，第二个开始一定落在第一个结束之后。
  order.length = 0;
  await Promise.all([record('room:A', 'A2'), record('room:A', 'A3')]);
  assert.deepEqual(order, ['start:A2', 'end:A2', 'start:A3', 'end:A3'], '同一房间必须串行');
});

test('锁释放后队列可重新使用，不会卡死', async () => {
  const acquire = createLockQueue();
  const first = await acquire('room:A');
  first();
  const second = await acquire('room:A');
  second();
  const third = await acquire('global');
  third();
});

test('前一个事务抛错，排队中的请求仍能继续', async () => {
  const acquire = createLockQueue();
  const order = [];
  const failing = (async () => {
    const release = await acquire('room:A');
    try {
      order.push('fail-start');
      throw new Error('boom');
    } finally {
      order.push('fail-end');
      release();
    }
  })();
  const follower = (async () => {
    const release = await acquire('room:A');
    order.push('next-start');
    release();
  })();
  await assert.rejects(failing, /boom/);
  await follower;
  assert.deepEqual(order, ['fail-start', 'fail-end', 'next-start']);
});
