-- =====================================================================
-- run_all.sql
-- BÀI TẬP LỚN 2 - HỆ CƠ SỞ DỮ LIỆU (CO2013) - HK261
-- NHÓM 03: Tuấn (2353272) – Trưởng nhóm, Hiếu (2352325)
-- GV: ThS. Nguyễn Minh Tâm
--
-- SCRIPT CHẠY TOÀN BỘ TỪ ĐẦU ĐẾN CUỐI — ĐÁP ỨNG YÊU CẦU 4.2 (1 file SQL chạy được)
-- Cách chạy:
--   mysql -u root -p < run_all.sql
-- Hoặc trong MySQL Workbench: File > Open SQL Script > run_all.sql > Execute
--
-- Thứ tự chạy:
--   1. 01_create_database.sql           - Tạo schema + 24 bảng + 41 indexes
--   2. 06_triggers.sql                   - 11 triggers (chạy trước INSERT để sinh mã tự động)
--   3. 03_insert_data.sql                - INSERT 318 dòng dữ liệu mẫu
--   4. 05_stored_procedures_functions.sql - 4 functions + 6 procedures
--   5. 07_views.sql                      - 8 views
--   6. 04_create_user_smanager.sql       - Tạo user sManager (chạy bằng root)
--   7. 08_queries.sql (tùy chọn)         - Truy vấn mẫu để kiểm tra
-- =====================================================================

-- =====================================================================
-- BƯỚC 1: Tạo database và 24 bảng
-- =====================================================================
-- Các script chứa tiếng Việt: phải đọc/ghi bằng utf8mb4, nếu không tên món,
-- danh mục, hạng hội viên sẽ bị lưu thành ký tự rác.
SET NAMES utf8mb4;
SOURCE 01_create_database.sql;

-- =====================================================================
-- BƯỚC 2: Tạo triggers (trước khi INSERT để sinh mã tự động)
-- =====================================================================
SOURCE 06_triggers.sql;

-- =====================================================================
-- BƯỚC 3: INSERT dữ liệu mẫu
-- =====================================================================
SOURCE 03_insert_data.sql;

-- =====================================================================
-- BƯỚC 4: Tạo Stored Procedures và Functions
-- =====================================================================
SOURCE 05_stored_procedures_functions.sql;

-- =====================================================================
-- BƯỚC 5: Tạo Views
-- =====================================================================
SOURCE 07_views.sql;

-- =====================================================================
-- BƯỚC 5b: Bổ sung bảng bếp / công thức / thanh toán và các tính năng nâng cấp
-- =====================================================================
SOURCE 09_kitchen_recipes_payment.sql;
SOURCE 10_upgrade_features.sql;
-- Bước 5c: hội viên (hạng, chi tiêu, ngày sinh), vai trò Owner, trạm bếp/bar
SOURCE 11_upgrade_members_owner_bar.sql;

-- =====================================================================
-- BƯỚC 6: Tạo user sManager (cần quyền root)
-- =====================================================================
SOURCE 04_create_user_smanager.sql;

-- =====================================================================
-- BƯỚC 7 (tùy chọn): Chạy truy vấn mẫu để kiểm tra
-- =====================================================================
-- SOURCE 08_queries.sql;

-- =====================================================================
-- THÔNG BÁO HOÀN THÀNH
-- =====================================================================
SELECT
    'SETUP COMPLETE' AS Status,
    (SELECT COUNT(*) FROM information_schema.tables
     WHERE table_schema = 'restaurant_cafe_db') AS TablesCreated,
    (SELECT COUNT(*) FROM information_schema.triggers
     WHERE trigger_schema = 'restaurant_cafe_db') AS TriggersCreated,
    (SELECT COUNT(*) FROM information_schema.routines
     WHERE routine_schema = 'restaurant_cafe_db') AS RoutinesCreated,
    (SELECT COUNT(*) FROM information_schema.views
     WHERE table_schema = 'restaurant_cafe_db') AS ViewsCreated;

-- =====================================================================
-- THÔNG TIN ĐĂNG NHẬP
-- =====================================================================
-- DBA (root):       mysql -u root -p
-- App user:         mysql -u sManager -pBistro@2026 restaurant_cafe_db
-- =====================================================================
