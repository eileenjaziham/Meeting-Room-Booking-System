-- ============================================================
-- 增量迁移：用途类别选项声明 + 抽查标记（2026-12-17）
-- 适用：已执行 2026-12-16-auto-review.sql 的库；不会清空任何数据。
-- 执行：mysql -uroot -p --default-character-set=utf8mb4 < database/migrations/2026-12-17-purpose-type.sql
-- 幂等：字段先查 information_schema 再建，重复执行不报错。
-- ============================================================

SET NAMES utf8mb4;
USE `meeting_room_booking`;

-- declared_type：用户选择声明的用途类别（class_meeting / homework_film / other，旧客户端为 NULL）
SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN declared_type VARCHAR(40) NULL',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'declared_type');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- spot_check：声明类别与用途文本明显不符时为 1（仅标记抽查，不阻塞自动审核）
SET @sql = (SELECT IF(COUNT(*) = 0,
    'ALTER TABLE reservations ADD COLUMN spot_check TINYINT NOT NULL DEFAULT 0',
    'DO 0')
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reservations' AND COLUMN_NAME = 'spot_check');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;
