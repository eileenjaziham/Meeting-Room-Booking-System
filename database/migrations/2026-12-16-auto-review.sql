-- ============================================================
-- 增量迁移：自动审核批次 + 冲突分配（2026-12-16）
-- 适用：已经用旧版 mysql-init.sql 建过库的环境，不会清空任何数据。
-- 执行：mysql -uroot -p --default-character-set=utf8mb4 < database/migrations/2026-12-16-auto-review.sql
--
-- 幂等：字段、索引、约束都先查 information_schema 再建，重复执行不报错。
-- 全新部署不需要执行本文件，直接用最新的 database/mysql-init.sql 即可。
-- ============================================================

SET NAMES utf8mb4;
USE `meeting_room_booking`;

-- ---------- 1. reservations：自动审核与冲突分配字段 ----------
SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN original_room_id VARCHAR(191) NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'original_room_id');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN accept_swap TINYINT NOT NULL DEFAULT 0',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'accept_swap');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN category VARCHAR(40) NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'category');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN priority INT NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'priority');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN rule_version VARCHAR(40) NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'rule_version');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN batch_id VARCHAR(40) NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'batch_id');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN estimated_batch_at BIGINT NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'estimated_batch_at');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN fail_reason VARCHAR(500) NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'fail_reason');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN supplement_note VARCHAR(500) NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'supplement_note');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- 存量数据：原选房间 = 当前房间
UPDATE reservations SET original_room_id = room_id WHERE original_room_id IS NULL;

-- ---------- 2. 状态约束放行自动审核新状态 ----------
SET @sql = (SELECT IF(COUNT(*) > 0,
    'ALTER TABLE reservations DROP CHECK reservations_status_check_v2',
    'DO 0')
  FROM information_schema.TABLE_CONSTRAINTS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations'
    AND CONSTRAINT_NAME = 'reservations_status_check_v2');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

ALTER TABLE reservations
  ADD CONSTRAINT reservations_status_check_v2
  CHECK (status IN ('pending','auto_pending','manual_pending','unassigned','timely_missed','approved','rejected','cancelled','expired','completed','no_show'));

-- 存量 pending 统一转「待人工审核」：最保守，不会丢单，由管理员处理。
UPDATE reservations SET status = 'manual_pending' WHERE status = 'pending';

-- ---------- 3. 自动审核批次记录 ----------
-- 一行 = 一个 15 分钟批次（00/15/30/45），主键即批次号（如 b202612161430）。
-- 唯一键 + 先插后跑保证多实例/重复触发时同一批次只执行一轮。
CREATE TABLE IF NOT EXISTS review_batches (
  id VARCHAR(40) NOT NULL PRIMARY KEY,
  deadline_at BIGINT NOT NULL,
  started_at BIGINT NULL,
  finished_at BIGINT NULL,
  status VARCHAR(20) NOT NULL DEFAULT 'running',
  solver_status VARCHAR(40) NULL,
  assigned_count INT NOT NULL DEFAULT 0,
  total_count INT NOT NULL DEFAULT 0,
  fail_reason VARCHAR(500) NULL,
  retry_count INT NOT NULL DEFAULT 0,
  CONSTRAINT review_batches_status_check CHECK (status IN ('running','success','partial','failed'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------- 4. 批次扫描索引 ----------
SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD KEY reservations_batch (status, created_at)',
    'DO 0')
  FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND INDEX_NAME = 'reservations_batch');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;
