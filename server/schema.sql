-- 所有客户端禁止直连这些表。仅服务端数据库角色可读写。
-- 作用域锁：'room:<id>' 串行同一房间的写操作，'global' 保护跨房间元数据。
CREATE TABLE IF NOT EXISTS scope_locks (scope_key text PRIMARY KEY);
INSERT INTO scope_locks(scope_key) VALUES('global') ON CONFLICT DO NOTHING;
CREATE TABLE IF NOT EXISTS users (id text PRIMARY KEY, data jsonb NOT NULL);
CREATE UNIQUE INDEX IF NOT EXISTS users_verified_number ON users ((data->>'studentNo'))
  WHERE data->>'verification'='approved';
CREATE TABLE IF NOT EXISTS rooms (id text PRIMARY KEY, data jsonb NOT NULL);
CREATE TABLE IF NOT EXISTS admin_grants (user_id text PRIMARY KEY REFERENCES users(id), data jsonb NOT NULL);
CREATE TABLE IF NOT EXISTS identity_reviews (
  id text PRIMARY KEY, user_id text NOT NULL REFERENCES users(id), data jsonb NOT NULL
);
CREATE INDEX IF NOT EXISTS identity_pending ON identity_reviews ((data->>'status'));
CREATE TABLE IF NOT EXISTS reservations (
  id text PRIMARY KEY, user_id text NOT NULL REFERENCES users(id),
  room_id text NOT NULL REFERENCES rooms(id), data jsonb NOT NULL,
  CHECK ((data->>'startAt')::bigint < (data->>'endAt')::bigint),
  CHECK (data->>'status' IN ('pending','approved','rejected','cancelled','expired','completed')),
  CHECK ((data->>'attendees')::integer > 0)
);
CREATE INDEX IF NOT EXISTS reservations_room_day ON reservations(room_id, (data->>'date'));
CREATE INDEX IF NOT EXISTS reservations_owner ON reservations(user_id, (data->>'status'));
CREATE TABLE IF NOT EXISTS idempotency (
  id text PRIMARY KEY, user_id text NOT NULL REFERENCES users(id), data jsonb NOT NULL
);
CREATE TABLE IF NOT EXISTS audit_logs (id text PRIMARY KEY, data jsonb NOT NULL);
CREATE TABLE IF NOT EXISTS feedback (
  id text PRIMARY KEY, user_id text NOT NULL REFERENCES users(id), data jsonb NOT NULL,
  CHECK (data->>'status' IN ('pending', 'replied')),
  CHECK (length(btrim(data->>'content')) BETWEEN 1 AND 1000)
);
CREATE UNIQUE INDEX IF NOT EXISTS feedback_request ON feedback (user_id, (data->>'requestId'));
CREATE INDEX IF NOT EXISTS feedback_owner_status ON feedback (user_id, (data->>'status'));
CREATE TABLE IF NOT EXISTS sessions (id text PRIMARY KEY, user_id text NOT NULL REFERENCES users(id), data jsonb NOT NULL);
CREATE INDEX IF NOT EXISTS sessions_expiry ON sessions (((data->>'expiresAt')::bigint));
CREATE TABLE IF NOT EXISTS room_blocks (id text PRIMARY KEY,room_id text NOT NULL REFERENCES rooms(id),data jsonb NOT NULL,
  CHECK ((data->>'startAt')::bigint < (data->>'endAt')::bigint),CHECK (data->>'status' IN ('active','released')));
CREATE INDEX IF NOT EXISTS room_blocks_room ON room_blocks(room_id,(data->>'status'));
CREATE TABLE IF NOT EXISTS notifications (id text PRIMARY KEY,user_id text NOT NULL REFERENCES users(id),data jsonb NOT NULL);
CREATE INDEX IF NOT EXISTS notifications_owner ON notifications(user_id);
-- 使用限制：到期由 data.endAt 推算，status 只表达是否被提前解除。
CREATE TABLE IF NOT EXISTS punishments (id text PRIMARY KEY,user_id text NOT NULL REFERENCES users(id),data jsonb NOT NULL,
  CHECK (data->>'status' IN ('active','released')),
  CHECK ((data->>'days')::integer BETWEEN 7 AND 180),
  CHECK ((data->>'startAt')::bigint < (data->>'endAt')::bigint));
CREATE INDEX IF NOT EXISTS punishments_owner ON punishments(user_id,(data->>'status'));
REVOKE ALL ON room_blocks,notifications,punishments FROM PUBLIC;
ALTER TABLE room_blocks ENABLE ROW LEVEL SECURITY;
ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE punishments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON scope_locks, users, rooms, admin_grants, identity_reviews, reservations, idempotency, audit_logs, feedback, sessions FROM PUBLIC;
-- 无客户端 RLS policy，客户端角色即使被平台授予表权限也不能读写。
-- 服务端须使用表所有者或获授权的 BYPASSRLS 角色。
ALTER TABLE scope_locks ENABLE ROW LEVEL SECURITY;
ALTER TABLE users ENABLE ROW LEVEL SECURITY;
ALTER TABLE rooms ENABLE ROW LEVEL SECURITY;
ALTER TABLE admin_grants ENABLE ROW LEVEL SECURITY;
ALTER TABLE identity_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE reservations ENABLE ROW LEVEL SECURITY;
ALTER TABLE idempotency ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE feedback ENABLE ROW LEVEL SECURITY;
ALTER TABLE sessions ENABLE ROW LEVEL SECURITY;
