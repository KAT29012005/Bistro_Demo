-- =====================================================================
-- test_04_user.sql — KIỂM THỬ 04_create_user_smanager.sql
--
-- File 04 tạo tài khoản MySQL 'sManager' có toàn quyền trên
-- database restaurant_cafe_db.
-- Test này chứng minh:
--   (1) Tài khoản sManager tồn tại và đang được dùng
--   (2) Có quyền SELECT / INSERT / UPDATE / DELETE / CREATE trên DB
--   (3) Có quyền tạo VIEW / ROUTINE / TRIGGER (app cần khi nâng cấp)
--   (4) Không có quyền quản trị toàn server (an toàn)
--
-- LƯU Ý: file này chạy bằng chính tài khoản sManager. Nếu chạy bằng root
-- thì các kiểm tra quyền vẫn đúng nhưng phản ánh quyền của root.
-- =====================================================================

SET NAMES utf8mb4;
USE restaurant_cafe_db;

-- ---------------------------------------------------------------------
-- 1. Đang đăng nhập bằng tài khoản nào
-- ---------------------------------------------------------------------
SET @who := CURRENT_USER();
CALL sp_test_assert('04', 'Đang kết nối bằng tài khoản sManager',
    @who LIKE 'sManager@%', CONCAT('CURRENT_USER() = ', @who));

-- ---------------------------------------------------------------------
-- 2. sManager có quyền trên database này (information_schema chỉ hiện
--    quyền của chính người đang đăng nhập)
-- ---------------------------------------------------------------------
SET @priv_cnt := (
    SELECT COUNT(DISTINCT PRIVILEGE_TYPE)
      FROM information_schema.SCHEMA_PRIVILEGES
     WHERE TABLE_SCHEMA = 'restaurant_cafe_db'
);
CALL sp_test_assert('04', 'sManager có >= 5 quyền riêng trên restaurant_cafe_db',
    @priv_cnt >= 5, CONCAT('Số quyền = ', @priv_cnt));

SET @dml := (
    SELECT COUNT(DISTINCT PRIVILEGE_TYPE)
      FROM information_schema.SCHEMA_PRIVILEGES
     WHERE TABLE_SCHEMA = 'restaurant_cafe_db'
       AND PRIVILEGE_TYPE IN ('SELECT','INSERT','UPDATE','DELETE')
);
CALL sp_test_assert('04', 'Có đủ 4 quyền dữ liệu SELECT/INSERT/UPDATE/DELETE',
    @dml = 4, CONCAT('Khớp = ', @dml, '/4'));

SET @ddl := (
    SELECT COUNT(DISTINCT PRIVILEGE_TYPE)
      FROM information_schema.SCHEMA_PRIVILEGES
     WHERE TABLE_SCHEMA = 'restaurant_cafe_db'
       AND PRIVILEGE_TYPE IN ('CREATE','DROP','ALTER','INDEX','CREATE VIEW',
                              'CREATE ROUTINE','ALTER ROUTINE','EXECUTE','TRIGGER')
);
CALL sp_test_assert('04', 'Có quyền tạo bảng/view/thủ tục/trigger', @ddl >= 4,
    CONCAT('Số quyền cấu trúc = ', @ddl));

-- ---------------------------------------------------------------------
-- 3. Quyền thực thi thật (không chỉ trên giấy)
-- ---------------------------------------------------------------------
CALL sp_test_expect_ok('04', 'Đọc được dữ liệu (SELECT)',
    'SELECT COUNT(*) FROM EMPLOYEE');

CALL sp_test_expect_ok('04', 'Tạo và xóa bảng tạm được (quyền CREATE)',
    'CREATE TEMPORARY TABLE _priv_check (id INT)');

DROP TEMPORARY TABLE IF EXISTS _priv_check;

CALL sp_test_expect_ok('04', 'Xem danh sách quyền bằng SHOW GRANTS',
    'SHOW GRANTS FOR CURRENT_USER()');

CALL sp_test_expect_ok('04', 'Gọi được thủ tục trong database (EXECUTE)',
    'CALL sp_get_low_stock_ingredients()');

-- ---------------------------------------------------------------------
-- 4. An toàn: không phải quyền quản trị server
-- ---------------------------------------------------------------------
SET @admin := (
    SELECT COUNT(*) FROM information_schema.USER_PRIVILEGES
     WHERE PRIVILEGE_TYPE IN ('SUPER','FILE','SHUTDOWN','PROCESS')
       AND GRANTEE LIKE '%sManager%'
);
CALL sp_test_assert('04', 'sManager không có quyền quản trị server (SUPER/FILE/SHUTDOWN)',
    @admin = 0, CONCAT('Số quyền nguy hiểm = ', @admin));

-- ---------------------------------------------------------------------
-- 5. Tài khoản ứng dụng dùng đúng database
-- ---------------------------------------------------------------------
SET @db := DATABASE();
CALL sp_test_assert('04', 'Phiên làm việc trỏ đúng database restaurant_cafe_db',
    @db = 'restaurant_cafe_db', CONCAT('DATABASE() = ', @db));

-- ---------------------------------------------------------------------
-- KẾT QUẢ FILE 04
-- ---------------------------------------------------------------------
SELECT TestID, TestName, Status, Detail
  FROM _test_log WHERE FileName = '04' ORDER BY TestID;

SELECT CONCAT('test_04_user: ',
              SUM(Status = 'PASS'), ' PASS / ',
              SUM(Status = 'FAIL'), ' FAIL / ',
              SUM(Status = 'SKIP'), ' SKIP') AS KetQua
  FROM _test_log WHERE FileName = '04';
