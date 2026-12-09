-- =====================================================================
-- 00_test_helpers.sql
-- Bộ công cụ dùng chung cho tất cả file test.
-- Chạy file này TRƯỚC các file test khác (hoặc chạy 99_run_all_tests.sql).
--
-- Cách hoạt động:
--   - Mỗi lần kiểm tra gọi sp_test_assert / sp_test_expect_error / ...
--   - Kết quả ghi vào bảng tạm _test_log (chỉ tồn tại trong phiên mysql).
--   - Cuối mỗi file in bảng PASS/FAIL để người chấm đọc.
-- =====================================================================

SET NAMES utf8mb4;
USE restaurant_cafe_db;

-- Bảng tạm ghi kết quả. TEMPORARY: không tạo rác trong database.
DROP TEMPORARY TABLE IF EXISTS _test_log;
CREATE TEMPORARY TABLE _test_log (
    TestID    INT AUTO_INCREMENT PRIMARY KEY,
    FileName  VARCHAR(40)  NOT NULL,
    TestName  VARCHAR(220) NOT NULL,
    Status    ENUM('PASS','FAIL','SKIP') NOT NULL,
    Detail    VARCHAR(600) NULL
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- H1. Ghi 1 kết quả kiểm tra
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_test_assert;
DELIMITER $$
CREATE PROCEDURE sp_test_assert(
    IN p_file   VARCHAR(40),
    IN p_name   VARCHAR(220),
    IN p_ok     TINYINT,
    IN p_detail VARCHAR(600)
)
BEGIN
    INSERT INTO _test_log (FileName, TestName, Status, Detail)
    VALUES (p_file, p_name, IF(p_ok = 1, 'PASS', 'FAIL'), p_detail);
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- H2. Ghi 1 kết quả bỏ qua (không kết luận đúng/sai)
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_test_skip;
DELIMITER $$
CREATE PROCEDURE sp_test_skip(
    IN p_file   VARCHAR(40),
    IN p_name   VARCHAR(220),
    IN p_detail VARCHAR(600)
)
BEGIN
    INSERT INTO _test_log (FileName, TestName, Status, Detail)
    VALUES (p_file, p_name, 'SKIP', p_detail);
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- H3. Chạy 1 câu SQL và ĐÒI HỎI câu đó bị MySQL từ chối.
--     Dùng để chứng minh CHECK / FK / UNIQUE / NOT NULL / trigger chặn dữ liệu sai.
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_test_expect_error;
DELIMITER $$
CREATE PROCEDURE sp_test_expect_error(
    IN p_file VARCHAR(40),
    IN p_name VARCHAR(220),
    IN p_sql  TEXT
)
BEGIN
    DECLARE v_err TINYINT DEFAULT 0;
    DECLARE v_msg VARCHAR(600) DEFAULT 'Không có lỗi';

    DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
        SET v_err = 1;
    END;

    SET @t_sql = p_sql;
    PREPARE st_expect FROM @t_sql;
    EXECUTE st_expect;
    DEALLOCATE PREPARE st_expect;

    CALL sp_test_assert(p_file, p_name, v_err,
        IF(v_err = 1, CONCAT('Bị từ chối đúng — ', v_msg), 'KHÔNG bị từ chối: test sai thiết kế'));
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- H4. Chạy 1 câu SQL và ĐÒI HỎI câu đó chạy được (không lỗi).
--     Dùng cho CALL thủ tục, INSERT hợp lệ, SHOW ...
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_test_expect_ok;
DELIMITER $$
CREATE PROCEDURE sp_test_expect_ok(
    IN p_file VARCHAR(40),
    IN p_name VARCHAR(220),
    IN p_sql  TEXT
)
BEGIN
    DECLARE v_err TINYINT DEFAULT 0;
    DECLARE v_msg VARCHAR(600) DEFAULT 'OK';

    DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
        SET v_err = 1;
    END;

    SET @t_sql = p_sql;
    PREPARE st_ok FROM @t_sql;
    EXECUTE st_ok;
    DEALLOCATE PREPARE st_ok;

    CALL sp_test_assert(p_file, p_name, IF(v_err = 0, 1, 0),
        IF(v_err = 0, 'Chạy được, không lỗi', CONCAT('LỖI: ', v_msg)));
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- H5. Kiểm tra 1 bảng (hoặc view) tồn tại
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_test_table_exists;
DELIMITER $$
CREATE PROCEDURE sp_test_table_exists(
    IN p_file  VARCHAR(40),
    IN p_table VARCHAR(64)
)
BEGIN
    DECLARE v_cnt INT DEFAULT 0;
    SELECT COUNT(*) INTO v_cnt
      FROM information_schema.TABLES
     WHERE TABLE_SCHEMA = DATABASE()
       AND TABLE_NAME = p_table;

    CALL sp_test_assert(p_file, CONCAT('Tồn tại đối tượng ', p_table), v_cnt = 1,
        IF(v_cnt = 1, 'Có', 'KHÔNG có'));
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- H6. Kiểm tra 1 bảng có ít nhất p_min dòng
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_test_min_rows;
DELIMITER $$
CREATE PROCEDURE sp_test_min_rows(
    IN p_file  VARCHAR(40),
    IN p_table VARCHAR(64),
    IN p_min   INT
)
BEGIN
    DECLARE v_cnt INT DEFAULT 0;

    SET @t_q = CONCAT('SELECT COUNT(*) INTO @t_c FROM `', p_table, '`');
    PREPARE st_min FROM @t_q;
    EXECUTE st_min;
    DEALLOCATE PREPARE st_min;
    SET v_cnt = @t_c;

    CALL sp_test_assert(p_file,
        CONCAT('Bảng ', p_table, ' có >= ', p_min, ' dòng'),
        v_cnt >= p_min,
        CONCAT('Thực tế = ', v_cnt, ' dòng'));
END$$
DELIMITER ;

SELECT 'HELPERS READY' AS Status;
