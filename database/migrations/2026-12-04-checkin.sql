-- ============================================================
-- 增量迁移：签到功能 + 未签到释放（2026-12-04）
-- 适用：已经用旧版 mysql-init.sql 建过库的环境，不会清空任何数据。
-- 执行：mysql -uroot -p --default-character-set=utf8mb4 < database/migrations/2026-12-04-checkin.sql
--
-- 幂等：字段、索引、约束都先查 information_schema 再建，重复执行不报错。
-- 全新部署不需要执行本文件，直接用最新的 database/mysql-init.sql 即可。
-- ============================================================

SET NAMES utf8mb4;
USE `meeting_room_booking`;

-- ---------- 1. rooms：签到定位基准点 ----------
SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE rooms ADD COLUMN latitude DECIMAL(10,7) NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'rooms' AND COLUMN_NAME = 'latitude');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE rooms ADD COLUMN longitude DECIMAL(10,7) NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'rooms' AND COLUMN_NAME = 'longitude');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- ---------- 2. reservations：签到结果 ----------
SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN checkin_at BIGINT NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'checkin_at');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN checkin_photo MEDIUMTEXT NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'checkin_photo');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN checkin_lat DECIMAL(10,7) NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'checkin_lat');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN checkin_lng DECIMAL(10,7) NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'checkin_lng');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN checkin_distance INT NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'checkin_distance');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- ---------- 3. 状态约束放行 no_show ----------
SET @sql = (SELECT IF(COUNT(*) > 0,
    'ALTER TABLE reservations DROP CHECK reservations_status_check_v2',
    'DO 0')
  FROM information_schema.TABLE_CONSTRAINTS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations'
    AND CONSTRAINT_NAME = 'reservations_status_check_v2');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- 注意：加入自动审核新状态（2026-12-16）后，这条约束必须是“全集”，
-- 否则对已升级的库重新按顺序执行迁移时会把约束收窄、拒绝存量新状态数据（ERROR 3819）。
ALTER TABLE reservations
  ADD CONSTRAINT reservations_status_check_v2
  CHECK (status IN ('pending','auto_pending','manual_pending','unassigned','timely_missed','approved','rejected','cancelled','expired','completed','no_show'));

-- ---------- 4. 释放扫描用的索引 ----------
SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD KEY reservations_checkin (status, start_at)',
    'DO 0')
  FROM information_schema.STATISTICS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND INDEX_NAME = 'reservations_checkin');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- ---------- 5. 房间坐标（仅补空值，不覆盖已校准的坐标） ----------
-- 坐标系 GCJ-02，与微信 wx.getLocation({type:'gcj02'}) 一致。
-- 取「华中师范大学南湖校区 · 教学实验综合楼（雄楚大道382号）」点位。
-- 实测有偏差时：UPDATE rooms SET latitude=?, longitude=? WHERE id=?;
UPDATE rooms SET latitude = 30.5085480, longitude = 114.3591840
WHERE latitude IS NULL OR longitude IS NULL;

SELECT id, number, latitude, longitude FROM rooms ORDER BY id;
