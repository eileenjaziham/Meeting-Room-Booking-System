# 架构与数据一致性

原生小程序只负责展示、输入及请求。`utils/api.js` 在 `local` 下发 HTTP 请求，在 `cloud` 下调用微信云函数；二者调用相同 `server/service.js`。所有权威身份、状态、人数、时间和冲突校验均在服务端。任何客户端 `role`、`isAdmin`、`status` 或用户 ID 都不授予权限。

## 数据表

| 表 | 关键字段和约束 |
|---|---|
| users | id 主键；data 包含核验资料；已通过 studentNo 部分唯一索引 |
| rooms | 房间ID主键；五间固定容量/设备按Pixso；settingsVersion支持已有资料无损升级 |
| admin_grants | user_id 主键/外键；独立授权来源 |
| identity_reviews | id、user_id 外键；资料快照、状态、处理人/时间/原因；待办状态索引 |
| reservations | id、user_id/room_id 外键；data 为业务快照；状态枚举、正人数、起止顺序 CHECK；房间日期/归属状态索引 |
| idempotency | 用户作用域请求键的散列主键、user_id 外键、输入摘要及原预约 ID |
| audit_logs | 操作者、对象、动作、原因及时间；不记录令牌或校园密码 |
| feedback | 本人user_id外键、类型、正文、处理状态/回复、处理人/时间；用户作用域请求键唯一索引，启用RLS无客户端策略 |
| sessions | 本地令牌SHA256哈希、user_id外键和有效期，启用RLS；不存原始令牌 |
| scope_locks | 每行一把锁：`room:<房间ID>`、`user:<用户ID>`、`global`；房间事务持 global 共享锁 |

JSON 便于五周课程演示保存资料和预约快照；用户/房间关系、唯一性、预约状态及基本数据合法性仍有 SQL 约束。MySQL 表结构在 `server/schema.mysql.sql`，本地一条命令初始化为 `npm run db:init`（按 `.env` 建库 → 建表 → 写入 `server/seed.js` 的会议室与账号），纯 SQL 版本 `database/mysql-init.sql` 由 `npm run db:sql` 从同两份文件生成，二者不会漂移；迁库仍用 `scripts/migrate-pglite-to-mysql.js`。业务层只更新变化记录，不清空表或重写整个数据库。

## 一次预约事务

1. MySQL 使用 `START TRANSACTION`（保持 REPEATABLE READ），PostgreSQL/PGlite 使用 `BEGIN ISOLATION LEVEL READ COMMITTED`。
2. 按操作声明锁作用域：取消、审批、停用加 `room:<房间ID>`；首页加 `user:<本人ID>`；会议室增删、身份审核加 `global`。房间事务先对 `global` 行取共享锁（`FOR SHARE`），再对自己的行取排他锁（`FOR UPDATE`），于是不同房间互不阻塞，会议室增删这类全局操作仍与所有房间事务互斥。
3. 预约创建在 MySQL 上不取应用层锁，改用 `INSERT ... SELECT ... WHERE NOT EXISTS`，把冲突判定交给数据库在提交点完成（`reservations` 与 `room_blocks` 各一个子查询，强制走 `reservations_room_day`、`room_blocks_room` 索引）。`affectedRows = 0` 即冲突。应用层仍先跑一遍冲突判断，但只用于给出具体时段提示，不作为最终依据。
4. 进程内的排队同样按锁键分桶（`createLockQueue`），不同房间各排各的队；只改数据库行锁而不改这里，请求仍会在进程内串成一队。
5. 获取锁后读取最新业务状态，按服务端当前时间计算失效/完成，检查请求幂等摘要。持房间锁时只读该房间的预约与停用记录。
6. 校验已核验身份、房间、字段、容量、北京时间及冲突；冲突判据 `new.start < old.end && new.end > old.start`。
7. 在同一事务写预约、幂等映射和最低限度操作日志，再 `COMMIT`；任何错误 `ROLLBACK`。

同一房间的取消、审批、停用共用一把锁，不会交错形成重复占用；不同房间可以并行提交。教师不能覆盖学生已待确认时段。MySQL、PostgreSQL 使用数据库行锁，PGlite 只有一条连接，仍强制整体串行（`global`）以保证 BEGIN 不交错。所有业务写入必须走此事务入口，数据库控制台人工写入须停业务并复核一致性。

并发实测（MySQL 8，本地）：另一房间的事务等待 12ms，同一房间的事务等待 384ms（前一个占 400ms）。

预约创建的原子插入实测：20 路并发抢同一时段只有 1 条成功；与已有 09:00—10:00 重叠的 09:30—10:30 被拒，相邻的 10:00—11:00 通过；停用时段内的预约返回 `ROOM_UNAVAILABLE`。

**已知限制：** `INSERT ... WHERE NOT EXISTS` 的正确性依赖 REPEATABLE READ 的间隙锁。换到 READ COMMITTED 可以让同房间不同日期并行（实测 16ms），但 20 路抢同一时段会进 2 条（重复预约），因此保留 RR。代价是间隙锁覆盖「该房间较晚日期之前的所有插入位置」，同房间不同日期仍会互相等待（实测 522ms）。要真正做到按时间段并行，只能把 08:00—22:00 切成固定槽位，用 `(room_id, date, slot)` 唯一索引做等值锁，本课设未采用。

不持锁的只读操作（房间列表、预约列表、管理端统计）不再全量落库整理状态，展示状态统一由 `effective()` 按当前时间推算，避免并发只读请求重复写同一行、重复推送「已失效」通知。

## 状态与时间

状态为 pending、approved、rejected、cancelled、expired、completed。学生提交 pending，教师 approved。pending 在 `startAt <= now` 时有效状态为 expired；approved 在 `endAt <= now` 为 completed。服务端每个请求使用同一判断，即使落库整理未执行也不错误阻塞或逾期批准。事务报错回滚了整理字段，不会改变下一请求重新计算的结果。课设未部署独立定时任务。

存储 epoch 毫秒；日期解析明确 `+08:00`，业务口径 Asia/Shanghai，与运行主机时区无关。日期合法性通过实际日历回算校验；只接受 HH:mm，开始严格晚于服务器当前时间，08:00—22:00 内无额外时长上限，相邻允许。

## 身份边界

本地测试账号使用随机256位令牌，默认仅回环监听，令牌哈希和12小时有效期保存在数据库，进程重启不再丢失有效登录。显式执行`start:lan`才启用局域网演示：须绑定电脑私有IPv4并配置手机地址允许列表，在进入接口前按socket来源地址校验，不接受请求体或代理头伪造来源。云函数不包含测试登录路由，根据 `getWXContext()` 的 OPENID/APPID 生成内部 ID；首次登录仅创建未核验账号。人工批准才赋师生身份。首位管理员由运维 CLI 授权，管理员本人预约仍取其师生身份。学校 SSO 接入点为会话/身份适配层，尚未获得接口授权。

## 部署与恢复

CloudBase 包只包含共享服务及 PostgreSQL 驱动，未依赖云函数本地磁盘。先初始化数据库，再部署云函数；修改共享代码后必须 `cloud:prepare`，结构检查会校验副本。运行环境与测试数据库、开发账号独立。数据库备份和恢复由云环境负责人按批准的保留制度配置；本项目没有替用户开通任何付费资源。
