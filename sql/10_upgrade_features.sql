-- =====================================================================
-- 10_upgrade_features.sql
-- Nâng cấp hệ thống Bistro 03:
--   * Thông tin đặt bàn trên DINING_TABLE (khách, giờ, số khách, ghi chú)
--   * Phân loại + mức tồn tối đa cho INGREDIENT
--   * Số đơn hiển thị (OrderNo) quay vòng sau 100
--   * Bảng ATTENDANCE (chấm công) + ACCOUNT_TERMINATION (lý do nghỉ việc)
--   * Bảng SYSTEM_SETTING (liên hệ developer, cấu hình)
--   * Bổ sung bàn cho từng khu vực + dữ liệu đặt bàn mẫu
-- Chạy 1 lần sau 09_kitchen_recipes_payment.sql.
-- =====================================================================
-- Bắt buộc: script chứa tiếng Việt — đọc/ghi bằng utf8mb4 để không bị lỗi chữ
SET NAMES utf8mb4;

USE restaurant_cafe_db;

-- ---------------------------------------------------------------------
-- 0. Helper: thêm cột nếu chưa có (chạy lại script không bị lỗi)
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_add_column_if_missing;
DELIMITER $$
CREATE PROCEDURE sp_add_column_if_missing(IN p_table VARCHAR(64), IN p_column VARCHAR(64), IN p_definition TEXT)
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.COLUMNS
     WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = p_table AND COLUMN_NAME = p_column
  ) THEN
    SET @ddl = CONCAT('ALTER TABLE `', p_table, '` ADD COLUMN `', p_column, '` ', p_definition);
    PREPARE stmt FROM @ddl;
    EXECUTE stmt;
    DEALLOCATE PREPARE stmt;
  END IF;
END$$
DELIMITER ;

CALL sp_add_column_if_missing('DINING_TABLE', 'BookingName',   'VARCHAR(100) NULL AFTER Status');
CALL sp_add_column_if_missing('DINING_TABLE', 'BookingPhone',  'VARCHAR(20) NULL AFTER BookingName');
CALL sp_add_column_if_missing('DINING_TABLE', 'BookingAt',     'DATETIME NULL AFTER BookingPhone');
CALL sp_add_column_if_missing('DINING_TABLE', 'BookingGuests', 'INT NULL AFTER BookingAt');
CALL sp_add_column_if_missing('DINING_TABLE', 'BookingNote',   'VARCHAR(255) NULL AFTER BookingGuests');

CALL sp_add_column_if_missing('INGREDIENT', 'Category',      "VARCHAR(40) NOT NULL DEFAULT 'Khác' AFTER Unit");
CALL sp_add_column_if_missing('INGREDIENT', 'MaxStockLevel', 'DECIMAL(10,2) NOT NULL DEFAULT 0 AFTER MinStockLevel');

CALL sp_add_column_if_missing('ORDER_TICKET', 'OrderNo', 'INT NULL AFTER OrderID');

DROP PROCEDURE sp_add_column_if_missing;

-- ---------------------------------------------------------------------
-- 1. Chấm công
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS ATTENDANCE (
    AttendanceID INT AUTO_INCREMENT PRIMARY KEY,
    EmployeeID   INT NOT NULL,
    WorkDate     DATE NOT NULL,
    CheckIn      DATETIME NULL,
    CheckOut     DATETIME NULL,
    Status       ENUM('Present','Late','Leave','Absent') NOT NULL DEFAULT 'Present',
    Note         VARCHAR(255) NULL,
    CreatedAt    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE KEY UQ_ATT_Employee_Date (EmployeeID, WorkDate),
    CONSTRAINT FK_ATT_Employee FOREIGN KEY (EmployeeID)
        REFERENCES EMPLOYEE(EmployeeID) ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 2. Lịch sử nghỉ việc / thu hồi tài khoản
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS ACCOUNT_TERMINATION (
    TerminationID  INT AUTO_INCREMENT PRIMARY KEY,
    EmployeeID     INT NOT NULL,
    ReasonCategory VARCHAR(60) NOT NULL,
    ReasonDetail   VARCHAR(255) NULL,
    TerminatedBy   INT NULL,
    TerminatedAt   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT FK_TERM_Employee FOREIGN KEY (EmployeeID)
        REFERENCES EMPLOYEE(EmployeeID) ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT FK_TERM_Manager FOREIGN KEY (TerminatedBy)
        REFERENCES EMPLOYEE(EmployeeID) ON DELETE SET NULL ON UPDATE CASCADE
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 3. Cấu hình hệ thống (liên hệ developer, thông tin quán)
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS SYSTEM_SETTING (
    SettingKey   VARCHAR(60) PRIMARY KEY,
    SettingValue TEXT NULL,
    UpdatedAt    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) ENGINE=InnoDB;

INSERT IGNORE INTO SYSTEM_SETTING (SettingKey, SettingValue) VALUES
('dev1_name',  'Nguyễn Minh Tuấn'),
('dev1_role',  'Developer · Backend & Cơ sở dữ liệu'),
('dev1_phone', '0907 162 635'),
('dev1_email', '2353272@hcmut.edu.vn'),
('dev2_name',  'Ngô Bùi Ngọc Hiếu'),
('dev2_role',  'Developer · Giao diện & Trải nghiệm'),
('dev2_phone', '0909 232 525'),
('dev2_email', '2352325@hcmut.edu.vn'),
('dev_note',   'Liên hệ khi cần bảo trì, nâng cấp hoặc xử lý sự cố hệ thống. Thời gian hỗ trợ: 08:00 – 21:00 hằng ngày.'),
('shop_hotline', '1900 0303'),
('shop_address', '03 Võ Văn Ngân, Thủ Đức, TP.HCM');

-- ---------------------------------------------------------------------
-- 4. Phân loại nguyên liệu + mức tồn tối đa (chỉ điền khi còn trống)
-- ---------------------------------------------------------------------
UPDATE INGREDIENT SET Category = 'Nguyên liệu đồ ăn'
 WHERE IngredientName IN ('Thịt bò','Thịt heo','Cá hồi','Rau xà lách','Bánh mì baguette','Trứng gà');

UPDATE INGREDIENT SET Category = 'Nguyên liệu nước'
 WHERE IngredientName IN ('Cà phê rang','Bột cà phê Ý','Trà đen','Trà xanh','Sữa đặc','Sữa tươi','Trân châu trắng');

UPDATE INGREDIENT SET Category = 'Gia vị & phụ liệu'
 WHERE IngredientName IN ('Đường','Đá viên');

UPDATE INGREDIENT SET MaxStockLevel = CASE IngredientName
    WHEN 'Cà phê rang'       THEN 100
    WHEN 'Sữa đặc'           THEN 200
    WHEN 'Sữa tươi'          THEN 150
    WHEN 'Đường'             THEN 100
    WHEN 'Đá viên'           THEN 300
    WHEN 'Trà đen'           THEN 30
    WHEN 'Trà xanh'          THEN 20
    WHEN 'Trân châu trắng'   THEN 60
    WHEN 'Bột cà phê Ý'      THEN 40
    WHEN 'Thịt bò'           THEN 100
    WHEN 'Thịt heo'          THEN 80
    WHEN 'Cá hồi'            THEN 20
    WHEN 'Rau xà lách'       THEN 40
    WHEN 'Bánh mì baguette'  THEN 300
    WHEN 'Trứng gà'          THEN 400
    ELSE 100 END
 WHERE MaxStockLevel = 0;

-- ---------------------------------------------------------------------
-- 5. Bổ sung bàn cho từng khu vực
--    Main Hall: T11-T12 | Garden: G06-G07 | VIP: V03
--    Terrace: R04-R05   | Bar Counter: B01-B04
-- ---------------------------------------------------------------------
INSERT IGNORE INTO DINING_TABLE (TableNumber, ZoneID, Capacity, Status)
SELECT 'T11', ZoneID, 4, 'Available' FROM ZONE WHERE ZoneName = 'Main Hall';
INSERT IGNORE INTO DINING_TABLE (TableNumber, ZoneID, Capacity, Status)
SELECT 'T12', ZoneID, 6, 'Available' FROM ZONE WHERE ZoneName = 'Main Hall';
INSERT IGNORE INTO DINING_TABLE (TableNumber, ZoneID, Capacity, Status)
SELECT 'G06', ZoneID, 4, 'Available' FROM ZONE WHERE ZoneName = 'Garden Zone';
INSERT IGNORE INTO DINING_TABLE (TableNumber, ZoneID, Capacity, Status)
SELECT 'G07', ZoneID, 8, 'Available' FROM ZONE WHERE ZoneName = 'Garden Zone';
INSERT IGNORE INTO DINING_TABLE (TableNumber, ZoneID, Capacity, Status)
SELECT 'V03', ZoneID, 4, 'Available' FROM ZONE WHERE ZoneName = 'VIP Room';
INSERT IGNORE INTO DINING_TABLE (TableNumber, ZoneID, Capacity, Status)
SELECT 'R04', ZoneID, 4, 'Available' FROM ZONE WHERE ZoneName = 'Terrace';
INSERT IGNORE INTO DINING_TABLE (TableNumber, ZoneID, Capacity, Status)
SELECT 'R05', ZoneID, 2, 'Available' FROM ZONE WHERE ZoneName = 'Terrace';
INSERT IGNORE INTO DINING_TABLE (TableNumber, ZoneID, Capacity, Status)
SELECT 'B01', ZoneID, 2, 'Available' FROM ZONE WHERE ZoneName = 'Bar Counter';
INSERT IGNORE INTO DINING_TABLE (TableNumber, ZoneID, Capacity, Status)
SELECT 'B02', ZoneID, 2, 'Available' FROM ZONE WHERE ZoneName = 'Bar Counter';
INSERT IGNORE INTO DINING_TABLE (TableNumber, ZoneID, Capacity, Status)
SELECT 'B03', ZoneID, 4, 'Available' FROM ZONE WHERE ZoneName = 'Bar Counter';
INSERT IGNORE INTO DINING_TABLE (TableNumber, ZoneID, Capacity, Status)
SELECT 'B04', ZoneID, 4, 'Available' FROM ZONE WHERE ZoneName = 'Bar Counter';

-- ---------------------------------------------------------------------
-- 6. Đặt bàn mẫu để bấm vào bàn là thấy thông tin khách
-- ---------------------------------------------------------------------
UPDATE DINING_TABLE
   SET Status = 'Reserved',
       BookingName = COALESCE(BookingName, 'Chị Thu Trang'),
       BookingPhone = COALESCE(BookingPhone, '0912 345 678'),
       BookingAt = COALESCE(BookingAt, TIMESTAMP(CURDATE(), '19:30:00')),
       BookingGuests = COALESCE(BookingGuests, Capacity),
       BookingNote = COALESCE(BookingNote, 'Bàn gần sân khấu, có trẻ em')
 WHERE TableNumber = 'T04';

UPDATE DINING_TABLE
   SET Status = 'Reserved',
       BookingName = COALESCE(BookingName, 'Anh Quốc Bảo'),
       BookingPhone = COALESCE(BookingPhone, '0987 654 321'),
       BookingAt = COALESCE(BookingAt, TIMESTAMP(CURDATE(), '20:00:00')),
       BookingGuests = COALESCE(BookingGuests, Capacity),
       BookingNote = COALESCE(BookingNote, 'Tiệc sinh nhật 6 người, cần bánh kem')
 WHERE TableNumber = 'V01';

-- ---------------------------------------------------------------------
-- 7. Số đơn hiển thị: đánh số lại theo từng ngày, quay vòng 1..100
-- ---------------------------------------------------------------------
UPDATE ORDER_TICKET o
  JOIN (
    SELECT OrderID,
           ROW_NUMBER() OVER (PARTITION BY DATE(OrderDate) ORDER BY OrderID) AS rn
      FROM ORDER_TICKET
  ) x ON x.OrderID = o.OrderID
   SET o.OrderNo = ((x.rn - 1) % 100) + 1
 WHERE o.OrderNo IS NULL;

-- ---------------------------------------------------------------------
-- 8. Lịch làm việc + chấm công mẫu cho tháng hiện tại (chỉ khi còn trống)
-- ---------------------------------------------------------------------
INSERT INTO WORK_SHIFT (EmployeeID, ShiftDate, StartTime, EndTime, Note)
SELECT e.EmployeeID, d.ShiftDate, '08:00:00', '16:00:00', 'Đăng ký lịch làm việc'
  FROM EMPLOYEE e
  JOIN (
    SELECT CURDATE() - INTERVAL n DAY AS ShiftDate
      FROM (SELECT 1 AS n UNION ALL SELECT 2 UNION ALL SELECT 3
            UNION ALL SELECT 4 UNION ALL SELECT 5) days
  ) d
 WHERE e.EmployeeCode IN ('EMP002','EMP003','EMP005','EMP008')
   AND NOT EXISTS (
     SELECT 1 FROM WORK_SHIFT ws
      WHERE ws.EmployeeID = e.EmployeeID
        AND MONTH(ws.ShiftDate) = MONTH(CURDATE())
        AND YEAR(ws.ShiftDate) = YEAR(CURDATE())
   );

INSERT IGNORE INTO ATTENDANCE (EmployeeID, WorkDate, CheckIn, CheckOut, Status, Note)
SELECT e.EmployeeID,
       d.ShiftDate,
       TIMESTAMP(d.ShiftDate, '07:55:00'),
       TIMESTAMP(d.ShiftDate, '16:05:00'),
       'Present',
       'Chấm công mẫu'
  FROM EMPLOYEE e
  JOIN (
    SELECT CURDATE() - INTERVAL n DAY AS ShiftDate
      FROM (SELECT 1 AS n UNION ALL SELECT 2 UNION ALL SELECT 3) days
  ) d
 WHERE e.EmployeeCode IN ('EMP003','EMP005','EMP008');

-- ---------------------------------------------------------------------
-- 9. Kiểm tra nhanh
-- ---------------------------------------------------------------------
SELECT 'DINING_TABLE' AS Bang, COUNT(*) AS SoDong FROM DINING_TABLE
UNION ALL SELECT 'INGREDIENT', COUNT(*) FROM INGREDIENT
UNION ALL SELECT 'ATTENDANCE', COUNT(*) FROM ATTENDANCE
UNION ALL SELECT 'SYSTEM_SETTING', COUNT(*) FROM SYSTEM_SETTING;
