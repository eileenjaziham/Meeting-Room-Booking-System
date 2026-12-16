-- 后端数据库初始化脚本（建库 + 建表 + 演示数据），供 Spring Boot 后端使用。
-- 后端工程：D:\work\school\Meeting-Room-Booking-System-Backend
--
-- 执行方式（需要 MySQL 8.0.16+ 的 mysql 客户端，在本仓库根目录执行）：
--   mysql -uroot -p --default-character-set=utf8mb4 < database/mysql-init.sql
--
-- 目标库：`meeting_room_booking`（改用其他库名时，把下面三处库名和 backend 的
-- application.yml / DB_URL 一起替换）。脚本可重复执行，已有数据不会被重复写入。

SET NAMES utf8mb4;
CREATE DATABASE IF NOT EXISTS `meeting_room_booking` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
ALTER DATABASE `meeting_room_booking` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE `meeting_room_booking`;

-- MySQL 8.0.16+ normalized schema. Core business values are columns, not JSON.
-- 作用域锁：每行一把锁。'room:<会议室id>' 只串行同一房间的写操作，互不影响；
-- 'global' 只用于会议室增删、身份审核这类跨房间元数据，不参与日常预约。
CREATE TABLE IF NOT EXISTS scope_locks (
  scope_key VARCHAR(191) NOT NULL PRIMARY KEY
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
INSERT IGNORE INTO scope_locks (scope_key) VALUES ('global');

CREATE TABLE IF NOT EXISTS users (
  id VARCHAR(191) NOT NULL PRIMARY KEY, password VARCHAR(255) NULL, name VARCHAR(100) NOT NULL DEFAULT '', student_no VARCHAR(64) NOT NULL DEFAULT '',
  identity_type VARCHAR(20) NULL, verification VARCHAR(20) NOT NULL DEFAULT 'unsubmitted', phone VARCHAR(20) NOT NULL DEFAULT '', avatar_url TEXT NULL, avatar_updated_at BIGINT NULL,
  UNIQUE KEY users_verified_number (student_no, verification), KEY users_verification (verification)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS rooms (
  id VARCHAR(191) NOT NULL PRIMARY KEY, number VARCHAR(50) NOT NULL, capacity INT NULL, location VARCHAR(255) NOT NULL, equipment VARCHAR(255) NOT NULL, open_time VARCHAR(50) NOT NULL,
  photo MEDIUMTEXT NULL, photo_note VARCHAR(255) NULL, settings_version VARCHAR(100) NULL,
  -- 签到定位基准点，坐标系 GCJ-02（与微信 wx.getLocation type=gcj02 一致）。
  -- 为 NULL 时该房间不做距离校验，只记录签到坐标。
  latitude DECIMAL(10,7) NULL, longitude DECIMAL(10,7) NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS admin_grants (
  user_id VARCHAR(191) NOT NULL PRIMARY KEY, source VARCHAR(100) NULL, created_at BIGINT NULL,
  CONSTRAINT admin_grants_user_fk_v2 FOREIGN KEY (user_id) REFERENCES users(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS identity_reviews (
  id VARCHAR(191) NOT NULL PRIMARY KEY, user_id VARCHAR(191) NOT NULL, profile_name VARCHAR(100) NOT NULL, profile_student_no VARCHAR(64) NOT NULL,
  profile_identity_type VARCHAR(20) NOT NULL, profile_phone VARCHAR(20) NOT NULL, status VARCHAR(20) NOT NULL, submitted_at BIGINT NOT NULL, reviewed_by VARCHAR(191) NULL, reviewed_at BIGINT NULL, reason VARCHAR(500) NULL,
  KEY identity_pending (status), CONSTRAINT identity_reviews_user_fk_v2 FOREIGN KEY (user_id) REFERENCES users(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS reservations (
  id VARCHAR(191) NOT NULL PRIMARY KEY, user_id VARCHAR(191) NOT NULL, room_id VARCHAR(191) NOT NULL, date_value DATE NOT NULL, start_time CHAR(5) NOT NULL, end_time CHAR(5) NOT NULL,
  start_at BIGINT NOT NULL, end_at BIGINT NOT NULL, responsible_teacher VARCHAR(100) NOT NULL, borrower_name VARCHAR(100) NOT NULL, purpose VARCHAR(500) NOT NULL, attendees INT NOT NULL,
  phone VARCHAR(20) NOT NULL, notes VARCHAR(1000) NOT NULL DEFAULT '', applicant_name VARCHAR(100) NOT NULL, student_no VARCHAR(64) NOT NULL, identity_type VARCHAR(20) NULL, status VARCHAR(20) NOT NULL,
  created_at BIGINT NOT NULL, state_changed_at BIGINT NULL, reviewed_by VARCHAR(191) NULL, reviewed_at BIGINT NULL, reason VARCHAR(500) NULL, cancelled_by VARCHAR(191) NULL, cancelled_at BIGINT NULL, cancellation_type VARCHAR(50) NULL, block_id VARCHAR(191) NULL,
  -- 签到：会议开始后 15 分钟内、定位在房间 200 米内、且上传现场照片才算成功。
  -- checkin_photo 存 data URL，比较大，列表查询一律不取这一列。
  checkin_at BIGINT NULL, checkin_photo MEDIUMTEXT NULL, checkin_lat DECIMAL(10,7) NULL, checkin_lng DECIMAL(10,7) NULL, checkin_distance INT NULL,
  -- 自动审核与冲突分配（2026-12-16）：room_id 为实际分配房间，original_room_id 为原选房间。
  original_room_id VARCHAR(191) NULL, accept_swap TINYINT NOT NULL DEFAULT 0,
  category VARCHAR(40) NULL, priority INT NULL, rule_version VARCHAR(40) NULL,
  batch_id VARCHAR(40) NULL, estimated_batch_at BIGINT NULL, fail_reason VARCHAR(500) NULL, supplement_note VARCHAR(500) NULL,
  -- 用途类别声明（2026-12-17）：用户所选类别与“声明与文本不一致”抽查标记。
  declared_type VARCHAR(40) NULL, spot_check TINYINT NOT NULL DEFAULT 0,
  KEY reservations_room_day (room_id, date_value), KEY reservations_owner (user_id, status), KEY reservations_time (room_id, start_at, end_at), KEY reservations_checkin (status, start_at), KEY reservations_batch (status, created_at),
  CONSTRAINT reservations_user_fk_v2 FOREIGN KEY (user_id) REFERENCES users(id), CONSTRAINT reservations_room_fk_v2 FOREIGN KEY (room_id) REFERENCES rooms(id),
  CONSTRAINT reservations_time_check_v2 CHECK (start_at < end_at), CONSTRAINT reservations_attendees_check_v2 CHECK (attendees > 0),
  -- no_show = 开始后 15 分钟仍未签到，时段已释放给他人。
  -- auto_pending/manual_pending 待审核；unassigned 未分配；timely_missed 未能及时审核/分配；
  -- pending 仅存量兼容，迁移后不再产生。
  CONSTRAINT reservations_status_check_v2 CHECK (status IN ('pending','auto_pending','manual_pending','unassigned','timely_missed','approved','rejected','cancelled','expired','completed','no_show'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS idempotency (
  id VARCHAR(191) NOT NULL PRIMARY KEY, user_id VARCHAR(191) NOT NULL, fingerprint CHAR(64) NOT NULL, reservation_id VARCHAR(191) NOT NULL, created_at BIGINT NOT NULL,
  CONSTRAINT idempotency_user_fk_v2 FOREIGN KEY (user_id) REFERENCES users(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- 自动审核批次记录：主键即批次号（如 b202612161430），唯一键防多实例重复执行同一批次。
CREATE TABLE IF NOT EXISTS review_batches (
  id VARCHAR(40) NOT NULL PRIMARY KEY, deadline_at BIGINT NOT NULL, started_at BIGINT NULL, finished_at BIGINT NULL,
  status VARCHAR(20) NOT NULL DEFAULT 'running', solver_status VARCHAR(40) NULL,
  assigned_count INT NOT NULL DEFAULT 0, total_count INT NOT NULL DEFAULT 0, fail_reason VARCHAR(500) NULL, retry_count INT NOT NULL DEFAULT 0,
  CONSTRAINT review_batches_status_check CHECK (status IN ('running','success','partial','failed'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS audit_logs (
  id VARCHAR(191) NOT NULL PRIMARY KEY, actor_id VARCHAR(191) NULL, object_id VARCHAR(191) NULL, operation VARCHAR(100) NOT NULL, detail VARCHAR(1000) NULL, at BIGINT NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS feedback (
  id VARCHAR(191) NOT NULL PRIMARY KEY, user_id VARCHAR(191) NOT NULL, category VARCHAR(30) NOT NULL, content VARCHAR(1000) NOT NULL, request_id VARCHAR(100) NOT NULL, fingerprint CHAR(64) NOT NULL,
  status VARCHAR(20) NOT NULL, reply VARCHAR(1000) NULL, replied_by VARCHAR(191) NULL, replied_at BIGINT NULL, created_at BIGINT NOT NULL,
  UNIQUE KEY feedback_request (user_id, request_id), KEY feedback_owner_status (user_id, status),
  CONSTRAINT feedback_user_fk_v2 FOREIGN KEY (user_id) REFERENCES users(id), CONSTRAINT feedback_status_check_v2 CHECK (status IN ('pending','replied')),
  CONSTRAINT feedback_content_check_v2 CHECK (CHAR_LENGTH(TRIM(content)) BETWEEN 1 AND 1000)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS sessions (
  id VARCHAR(191) NOT NULL PRIMARY KEY, user_id VARCHAR(191) NOT NULL, expires_at BIGINT NOT NULL, KEY sessions_expiry (expires_at), CONSTRAINT sessions_user_fk_v2 FOREIGN KEY (user_id) REFERENCES users(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS room_blocks (
  id VARCHAR(191) NOT NULL PRIMARY KEY, room_id VARCHAR(191) NOT NULL, start_date DATE NOT NULL, end_date DATE NOT NULL, start_time CHAR(5) NOT NULL, end_time CHAR(5) NOT NULL,
  start_at BIGINT NOT NULL, end_at BIGINT NOT NULL, reason VARCHAR(200) NOT NULL, request_id VARCHAR(100) NULL, fingerprint CHAR(64) NOT NULL, status VARCHAR(20) NOT NULL, created_by VARCHAR(191) NOT NULL, created_at BIGINT NOT NULL, cancelled_count INT NOT NULL DEFAULT 0,
  released_at BIGINT NULL, released_by VARCHAR(191) NULL, release_reason VARCHAR(200) NULL, KEY room_blocks_room (room_id, status),
  CONSTRAINT room_blocks_room_fk_v2 FOREIGN KEY (room_id) REFERENCES rooms(id), CONSTRAINT room_blocks_time_check_v2 CHECK (start_at < end_at), CONSTRAINT room_blocks_status_check_v2 CHECK (status IN ('active','released'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS notifications (
  id VARCHAR(191) NOT NULL PRIMARY KEY, user_id VARCHAR(191) NOT NULL, reservation_id VARCHAR(191) NULL, type VARCHAR(100) NOT NULL, content VARCHAR(1000) NOT NULL, created_at BIGINT NOT NULL, read_at BIGINT NULL,
  KEY notifications_owner (user_id), CONSTRAINT notifications_user_fk_v2 FOREIGN KEY (user_id) REFERENCES users(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- 使用限制：管理员对违规用户施加的预约权限暂停。到期由 end_at 推算，status 只表达是否被提前解除。
CREATE TABLE IF NOT EXISTS punishments (
  id VARCHAR(191) NOT NULL PRIMARY KEY, user_id VARCHAR(191) NOT NULL, reason VARCHAR(200) NOT NULL, days INT NOT NULL,
  start_at BIGINT NOT NULL, end_at BIGINT NOT NULL, status VARCHAR(20) NOT NULL,
  created_by VARCHAR(191) NOT NULL, created_at BIGINT NOT NULL, released_at BIGINT NULL, released_by VARCHAR(191) NULL, release_reason VARCHAR(200) NULL,
  KEY punishments_owner (user_id, status), KEY punishments_active (status, end_at),
  CONSTRAINT punishments_user_fk_v2 FOREIGN KEY (user_id) REFERENCES users(id),
  CONSTRAINT punishments_status_check_v2 CHECK (status IN ('active','released')),
  CONSTRAINT punishments_days_check_v2 CHECK (days BETWEEN 7 AND 180),
  CONSTRAINT punishments_time_check_v2 CHECK (start_at < end_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- 会议室：五间固定房间，重复执行只刷新资料，不删房间。
-- 坐标取「华中师范大学南湖校区 · 教学实验综合楼（雄楚大道382号）」GCJ-02 点位，
-- 五间房在同一栋楼（7 楼为计算机学院办公区），共用一个基准点即可；
-- 若后续实测有偏差，直接 UPDATE rooms SET latitude=?, longitude=? WHERE id=?; 校准。
INSERT INTO rooms (id,number,capacity,location,equipment,open_time,photo,photo_note,settings_version,latitude,longitude) VALUES
('7060','7060',10,'南湖校区综合楼七楼','屏幕','08:00—22:00','/assets/meeting.png','原型示意图，非该房间实拍','pixso-2026-11-23',30.5085480,114.3591840),
('7081','7081',10,'南湖校区综合楼七楼','屏幕','08:00—22:00','/assets/meeting.png','原型示意图，非该房间实拍','pixso-2026-11-23',30.5085480,114.3591840),
('7091','7091',10,'南湖校区综合楼七楼','屏幕','08:00—22:00','/assets/meeting.png','原型示意图，非该房间实拍','pixso-2026-11-23',30.5085480,114.3591840),
('7119','7119',100,'南湖校区综合楼七楼','投影、音响、话筒','08:00—22:00','/assets/meeting.png','原型示意图，非该房间实拍','pixso-2026-11-23',30.5085480,114.3591840),
('7052','7052',40,'南湖校区综合楼七楼','屏幕','08:00—22:00','/assets/meeting.png','原型示意图，非该房间实拍','pixso-2026-11-23',30.5085480,114.3591840)
ON DUPLICATE KEY UPDATE number=VALUES(number), capacity=VALUES(capacity), location=VALUES(location), equipment=VALUES(equipment), open_time=VALUES(open_time), photo=VALUES(photo), photo_note=VALUES(photo_note), settings_version=VALUES(settings_version), latitude=VALUES(latitude), longitude=VALUES(longitude);

-- 演示账号：仅用于本地开发登录，不代表真实身份；重复执行会把密码重置为默认值。
INSERT INTO users (id,password,name,student_no,identity_type,verification,phone) VALUES
('demo-student','student123','测试学生甲','DEMO-S001','student','approved','13800000001'),
('demo-student2','student123','测试学生乙','DEMO-S002','student','approved','13800000002'),
('demo-teacher','teacher123','测试教师','DEMO-T001','teacher','approved','13800000003'),
('demo-admin','admin123','测试负责人','DEMO-A001','student','approved','13800000004'),
('demo-guest','guest123','','',NULL,'unsubmitted','')
ON DUPLICATE KEY UPDATE password=VALUES(password), name=VALUES(name), student_no=VALUES(student_no), identity_type=VALUES(identity_type), verification=VALUES(verification), phone=VALUES(phone);

-- 负责人授权：与师生核验状态解耦，只授予演示负责人。
INSERT INTO admin_grants (user_id,source,created_at) VALUES
('demo-admin','local-demo-seed',1767196800000)
ON DUPLICATE KEY UPDATE source=VALUES(source), created_at=VALUES(created_at);

-- 初始化结果概览
SELECT (SELECT COUNT(*) FROM rooms) AS rooms, (SELECT COUNT(*) FROM users) AS users, (SELECT COUNT(*) FROM admin_grants) AS admins;
