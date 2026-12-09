-- =====================================================================
-- 04_create_user_smanager.sql
-- BÀI TẬP LỚN 2 - HỆ CƠ SỞ DỮ LIỆU (CO2013) - HK261
-- NHÓM 03: Tuấn (2353272) – Trưởng nhóm, Hiếu (2352325)
-- GV: ThS. Nguyễn Minh Tâm
--
-- PHẦN 3.2: TẠO NGƯỜI DÙNG sManager — ĐÁP ỨNG YÊU CẦU 6.2 (0.5 điểm)
--   ✓ Đăng nhập bằng tài khoản DBA (root) và tạo người dùng có tên 'sManager'
--   ✓ Cấp toàn quyền truy cập cho người dùng này
--   ✓ Cấp thêm CREATE VIEW, CREATE ROUTINE, TRIGGER để app có thể tạo object
-- =====================================================================

-- LƯU Ý: Script này phải chạy bằng tài khoản root (DBA)
-- Cách chạy:
--   mysql -u root -p < 04_create_user_smanager.sql
-- Hoặc trong MySQL Workbench khi đã login bằng root

-- =====================================================================
-- 1. Xóa user sManager nếu đã tồn tại (tránh lỗi khi chạy lại)
-- =====================================================================
-- Bắt buộc: script chứa tiếng Việt — đọc/ghi bằng utf8mb4 để không bị lỗi chữ
SET NAMES utf8mb4;

DROP USER IF EXISTS 'sManager'@'localhost';
DROP USER IF EXISTS 'sManager'@'%';

-- =====================================================================
-- 2. Tạo user sManager
-- Password: 'Bistro@2026' (mạnh: 11 ký tự, có hoa-thường-số-đặc biệt)
-- Host: 'localhost' (chỉ kết nối từ máy local) + '%' (mọi host, cho demo)
-- =====================================================================
CREATE USER 'sManager'@'localhost' IDENTIFIED BY 'Bistro@2026';
CREATE USER 'sManager'@'%'         IDENTIFIED BY 'Bistro@2026';

-- =====================================================================
-- 3. Cấp toàn quyền truy cập cho sManager trên database restaurant_cafe_db
-- =====================================================================
GRANT ALL PRIVILEGES ON restaurant_cafe_db.*
TO 'sManager'@'localhost';

GRANT ALL PRIVILEGES ON restaurant_cafe_db.*
TO 'sManager'@'%';

-- =====================================================================
-- 4. Cấp quyền tạo view, thủ tục, function, trigger (nếu cần)
-- =====================================================================
GRANT CREATE VIEW, CREATE ROUTINE, TRIGGER
ON restaurant_cafe_db.*
TO 'sManager'@'localhost';

GRANT CREATE VIEW, CREATE ROUTINE, TRIGGER
ON restaurant_cafe_db.*
TO 'sManager'@'%';

-- =====================================================================
-- 5. Áp dụng các thay đổi quyền
-- =====================================================================
FLUSH PRIVILEGES;

-- =====================================================================
-- 6. Kiểm tra user đã tạo
-- =====================================================================
SELECT
    User,
    Host,
    authentication_string <> '' AS HasPassword
FROM mysql.user
WHERE User = 'sManager';

-- =====================================================================
-- 7. Kiểm tra quyền đã cấp
-- =====================================================================
SHOW GRANTS FOR 'sManager'@'localhost';
SHOW GRANTS FOR 'sManager'@'%';

-- =====================================================================
-- THÔNG TIN ĐĂNG NHẬP CHO ỨNG DỤNG (PHẦN 3)
-- =====================================================================
-- Host:     localhost
-- Port:     3306
-- User:     sManager
-- Password: Bistro@2026
-- Database: restaurant_cafe_db
-- =====================================================================
