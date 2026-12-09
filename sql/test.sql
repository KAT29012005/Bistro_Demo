-- ============================================================================
-- SCRIPT KIỂM THỬ & CHỨNG MINH TOÀN BỘ 10 FILE SQL GỐC - RESTAURANT_CAFE_DB
-- Thư mục gốc: demoDatabase2/sql/ (01 -> 10 + run_all.sql)
-- Database:    restaurant_cafe_db | App User: sManager
-- Cơ chế:      Mọi test INSERT/UPDATE/DELETE chạy trong TRANSACTION + ROLLBACK
--              Kết quả lưu trên TEMPORARY TABLE ENGINE=MEMORY (không bị mất khi ROLLBACK)
--              -> Chứng minh trực tiếp trên DB gốc nhưng giữ nguyên dữ liệu sạch 100%!
-- ============================================================================

SET NAMES utf8mb4;
SET AUTOCOMMIT = 1;
USE restaurant_cafe_db;

-- 1. Tạo bảng lưu kết quả kiểm thử (ENGINE=MEMORY không chịu tác động của ROLLBACK)
DROP TEMPORARY TABLE IF EXISTS tmp_test_report;
CREATE TEMPORARY TABLE tmp_test_report (
    TestID       VARCHAR(10)  NOT NULL,
    SqlFile      VARCHAR(45)  NOT NULL,
    CodeLines    VARCHAR(35)  NOT NULL,
    TestCase     VARCHAR(130) NOT NULL,
    Status       ENUM('PASS','FAIL') NOT NULL,
    ActualDetail VARCHAR(255) NOT NULL
) ENGINE=MEMORY;

-- 2. Thủ tục thực thi toàn bộ 27 test case (sẽ tự DROP sau khi chạy xong)
DROP PROCEDURE IF EXISTS sp_verify_restaurant_cafe_db;
DELIMITER $$

CREATE PROCEDURE sp_verify_restaurant_cafe_db()
BEGIN
    DECLARE v_has_err   TINYINT DEFAULT 0;
    DECLARE v_errmsg    VARCHAR(255) DEFAULT '';
    DECLARE v_cnt1      INT DEFAULT 0;
    DECLARE v_cnt2      INT DEFAULT 0;
    DECLARE v_cnt3      INT DEFAULT 0;
    DECLARE v_cnt4      INT DEFAULT 0;
    DECLARE v_dec1      DECIMAL(12,2) DEFAULT 0;
    DECLARE v_dec2      DECIMAL(12,2) DEFAULT 0;
    DECLARE v_dec3      DECIMAL(12,2) DEFAULT 0;
    DECLARE v_str1      VARCHAR(120) DEFAULT '';
    DECLARE v_str2      VARCHAR(120) DEFAULT '';
    DECLARE v_id1       INT DEFAULT 0;
    DECLARE v_id2       INT DEFAULT 0;

    -- Handler bắt lỗi SQL có chủ đích cho các Negative Test
    DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_errmsg = MESSAGE_TEXT;
        SET v_has_err = 1;
    END;

    -- ========================================================================
    -- FILE 1: 01_create_database.sql (DDL, Ràng buộc CHECK/FK, Generated Col, Index)
    -- ========================================================================

    -- T01_1: Đủ >= 25 bảng gốc (28 bảng sau khi chạy 10_upgrade_features.sql)
    SELECT COUNT(*) INTO v_cnt1
    FROM information_schema.TABLES
    WHERE TABLE_SCHEMA = 'restaurant_cafe_db' AND TABLE_TYPE = 'BASE TABLE';

    INSERT INTO tmp_test_report VALUES (
        'T01_1', '01_create_database.sql', 'L32-L486',
        'Khởi tạo đủ 25 bảng gốc (28 bảng sau khi chạy nâng cấp file 10)',
        IF(v_cnt1 >= 25, 'PASS', 'FAIL'),
        CONCAT('Số bảng hiện có trong restaurant_cafe_db = ', v_cnt1)
    );

    -- T01_2: Đủ 43 chỉ mục tối ưu IDX_* (L494-L536)
    SELECT COUNT(DISTINCT INDEX_NAME) INTO v_cnt1
    FROM information_schema.STATISTICS
    WHERE TABLE_SCHEMA = 'restaurant_cafe_db' AND INDEX_NAME LIKE 'IDX_%';

    INSERT INTO tmp_test_report VALUES (
        'T01_2', '01_create_database.sql', 'L494-L536',
        'Tạo đầy đủ >= 43 chỉ mục IDX_* trên khóa ngoại và cột tìm kiếm',
        IF(v_cnt1 >= 43, 'PASS', 'FAIL'),
        CONCAT('Số chỉ mục IDX_* = ', v_cnt1)
    );

    -- T01_3: Test cột GENERATED ALWAYS STORED (WORK_SHIFT.HoursWorked - L146)
    SET v_has_err = 0; SET v_errmsg = '';
    START TRANSACTION;
        INSERT INTO WORK_SHIFT (EmployeeID, ShiftDate, StartTime, EndTime, Note)
        VALUES (3, '2026-12-01', '08:00:00', '12:30:00', 'Test Generated Col');
        SELECT HoursWorked INTO v_dec1 FROM WORK_SHIFT WHERE ShiftID = LAST_INSERT_ID();
    ROLLBACK;

    INSERT INTO tmp_test_report VALUES (
        'T01_3', '01_create_database.sql', 'L146',
        'Cột GENERATED STORED WORK_SHIFT.HoursWorked tự tính 08:00->12:30 = 4.50h',
        IF(v_has_err = 0 AND v_dec1 = 4.50, 'PASS', 'FAIL'),
        CONCAT('HoursWorked = ', COALESCE(v_dec1, 'NULL'), IF(v_has_err = 1, CONCAT(' | Err: ', v_errmsg), ''))
    );

    -- T01_4: Negative Test CHECK 2 cột (CHK_WKS_Time_Order - L152)
    SET v_has_err = 0; SET v_errmsg = '';
    START TRANSACTION;
        INSERT INTO WORK_SHIFT (EmployeeID, ShiftDate, StartTime, EndTime)
        VALUES (3, '2026-12-01', '18:00:00', '08:00:00');
    ROLLBACK;

    INSERT INTO tmp_test_report VALUES (
        'T01_4', '01_create_database.sql', 'L152',
        '[Negative] CHECK 2 cột (CHK_WKS_Time_Order) chặn StartTime >= EndTime',
        IF(v_has_err = 1, 'PASS', 'FAIL'),
        IF(v_has_err = 1, CONCAT('Đã chặn đúng: ', LEFT(v_errmsg, 95)), 'LỖI: Không chặn được giờ ca ngược!')
    );

    -- T01_5: Negative Test FK phân cấp vai trò (FK_ORD_Waiter - L287)
    SET v_has_err = 0; SET v_errmsg = '';
    START TRANSACTION;
        -- EmployeeID = 1 là Manager, KHÔNG có trong bảng WAITER -> phải bị FK chặn
        INSERT INTO ORDER_TICKET (CustomerID, TableID, WaiterID, Status, TotalAmount)
        VALUES (1, 1, 1, 'Open', 0);
    ROLLBACK;

    INSERT INTO tmp_test_report VALUES (
        'T01_5', '01_create_database.sql', 'L287',
        '[Negative] FK_ORD_Waiter chặn Manager (ID=1) đứng tên phục vụ đơn hàng',
        IF(v_has_err = 1, 'PASS', 'FAIL'),
        IF(v_has_err = 1, CONCAT('Đã chặn đúng: ', LEFT(v_errmsg, 95)), 'LỖI: Không chặn được sai vai trò Waiter!')
    );

    -- ========================================================================
    -- FILE 2: 03_insert_data.sql (Dữ liệu mẫu 25 bảng gốc & toàn vẹn quan hệ)
    -- ========================================================================

    -- T03_1: Kiểm tra dữ liệu mẫu đã nạp vào các bảng trọng tâm (L30-L498)
    SELECT
        (SELECT COUNT(*) FROM EMPLOYEE)     +
        (SELECT COUNT(*) FROM MENU_ITEM)    +
        (SELECT COUNT(*) FROM CUSTOMER)     +
        (SELECT COUNT(*) FROM ORDER_TICKET) +
        (SELECT COUNT(*) FROM INVOICE)      +
        (SELECT COUNT(*) FROM INGREDIENT)   INTO v_cnt1;

    INSERT INTO tmp_test_report VALUES (
        'T03_1', '03_insert_data.sql', 'L30-L498',
        'Dữ liệu mẫu đã được nạp đầy đủ vào các bảng cốt lõi',
        IF(v_cnt1 >= 80, 'PASS', 'FAIL'),
        CONCAT('Tổng bản ghi 6 bảng chính = ', v_cnt1)
    );

    -- T03_2: Toàn vẹn dữ liệu (0 dòng ORDER_LINE mồ côi)
    SELECT COUNT(*) INTO v_cnt1
    FROM ORDER_LINE ol
    LEFT JOIN ORDER_TICKET ot ON ot.OrderID = ol.OrderID
    WHERE ot.OrderID IS NULL;

    INSERT INTO tmp_test_report VALUES (
        'T03_2', '03_insert_data.sql', 'L265-L319',
        'Toàn vẹn quan hệ: 0 dòng ORDER_LINE mồ côi',
        IF(v_cnt1 = 0, 'PASS', 'FAIL'),
        CONCAT('Số dòng mồ côi = ', v_cnt1)
    );

    -- ========================================================================
    -- FILE 3: 04_create_user_smanager.sql (Tạo user sManager & cấp quyền)
    -- ========================================================================

    -- T04_1: Kiểm tra quyền của user sManager trên schema restaurant_cafe_db (L26-L46)
    SELECT COUNT(DISTINCT GRANTEE) INTO v_cnt1
    FROM information_schema.SCHEMA_PRIVILEGES
    WHERE TABLE_SCHEMA = 'restaurant_cafe_db'
      AND GRANTEE LIKE '''sManager''%';

    INSERT INTO tmp_test_report VALUES (
        'T04_1', '04_create_user_smanager.sql', 'L26-L46, L67-L68',
        'User sManager đã được tạo và cấp quyền trên schema restaurant_cafe_db',
        IF(v_cnt1 >= 1, 'PASS', 'FAIL'),
        CONCAT('Số host grantee sManager được cấp quyền = ', v_cnt1)
    );

    -- ========================================================================
    -- FILE 4: 05_stored_procedures_functions.sql (4 Function & 6 Procedure)
    -- ========================================================================

    -- T05_1: fn_calculate_order_total (L37-L60) hợp lệ & chặn ID âm (L45-L48)
    SET v_dec1 = fn_calculate_order_total(1);
    SET v_has_err = 0; SET v_errmsg = '';
    SELECT fn_calculate_order_total(-1) INTO v_dec2;

    INSERT INTO tmp_test_report VALUES (
        'T05_1', '05_stored_procedures_functions.sql', 'L37-L60 (L45)',
        'fn_calculate_order_total(1) tính đúng & chặn OrderID <= 0 bằng SIGNAL 45000',
        IF(v_dec1 > 0 AND v_has_err = 1, 'PASS', 'FAIL'),
        CONCAT('Order #1 = ', v_dec1, ' VND | Negative(-1): ', LEFT(v_errmsg, 65))
    );

    -- T05_2: 3 Function còn lại (L75-L216)
    SET v_has_err = 0; SET v_errmsg = '';
    SET v_cnt1 = fn_get_employee_shift_count(3, 11);  -- Waiter #3 tháng 11
    SET v_cnt2 = fn_check_low_stock(1);               -- Nguyên liệu #1
    SET v_dec1 = fn_get_employee_payroll(3, 11);      -- Nhánh Waiter (L202)
    SET v_dec2 = fn_get_employee_payroll(1, 11);      -- Nhánh Manager

    INSERT INTO tmp_test_report VALUES (
        'T05_2', '05_stored_procedures_functions.sql', 'L75-L216 (L202)',
        '3 hàm shift_count, check_low_stock, payroll (nhánh Waiter & Manager)',
        IF(v_has_err = 0 AND v_dec2 > 0, 'PASS', 'FAIL'),
        CONCAT('Shift(3,11)=', v_cnt1, ' | LowStock(1)=', v_cnt2, ' | PayWaiter=', v_dec1, ' | PayMgr=', v_dec2)
    );

    -- T05_3: sp_calculate_monthly_revenue(11, 2026) (L233-L265)
    SET v_has_err = 0; SET v_errmsg = '';
    CALL sp_calculate_monthly_revenue(11, 2026, v_dec1, v_cnt1, v_dec2);

    INSERT INTO tmp_test_report VALUES (
        'T05_3', '05_stored_procedures_functions.sql', 'L233-L265',
        'sp_calculate_monthly_revenue(11, 2026) trả về 3 tham số OUT hợp lệ',
        IF(v_has_err = 0 AND v_dec1 > 0 AND v_cnt1 > 0, 'PASS', 'FAIL'),
        CONCAT('Doanh thu=', v_dec1, ' | Số HĐ=', v_cnt1, ' | TB=', v_dec2)
    );

    -- T05_4: sp_apply_promotion_to_order (L327-L413) — áp lần 1 OK, lần 2 chặn trùng
    SET v_has_err = 0; SET v_errmsg = '';
    START TRANSACTION;
        INSERT INTO ORDER_TICKET (CustomerID, TableID, WaiterID, Status, TotalAmount)
        VALUES (1, 1, 3, 'Open', 0);
        SET v_id1 = LAST_INSERT_ID();
        INSERT INTO ORDER_LINE (OrderID, LineNo, ItemID, Quantity, UnitPrice)
        VALUES (v_id1, 1, 1, 2, 100000); -- Trigger tự cộng TotalAmount = 200,000

        INSERT INTO PROMOTION (PromoCode, PromoName, DiscountType, DiscountValue, StartDate, EndDate, MinOrderValue, MaxDiscount, Status)
        VALUES ('TST_KM10', 'Test Promo 10%', 'Percent', 10.00, DATE_SUB(CURDATE(), INTERVAL 1 DAY), DATE_ADD(CURDATE(), INTERVAL 10 DAY), 100000, 50000, 'Active');
        SET v_id2 = LAST_INSERT_ID();

        -- Lần 1: giảm 10% của 200,000 = 20,000
        CALL sp_apply_promotion_to_order(v_id1, v_id2, v_dec1, v_str1);
        -- Lần 2: phải chặn áp trùng (L389-L390)
        CALL sp_apply_promotion_to_order(v_id1, v_id2, v_dec2, v_str2);
    ROLLBACK;

    INSERT INTO tmp_test_report VALUES (
        'T05_4', '05_stored_procedures_functions.sql', 'L327-L413 (L389, L407)',
        'sp_apply_promotion_to_order: áp lần 1 giảm 20,000đ, lần 2 chặn trùng',
        IF(v_has_err = 0 AND v_dec1 = 20000 AND v_str2 LIKE '%đã được áp dụng%', 'PASS', 'FAIL'),
        CONCAT('Lần 1: ', v_str1, ' | Lần 2: ', v_str2)
    );

    -- T05_5: sp_create_purchase_order với mảng JSON (L466-L528)
    SET v_has_err = 0; SET v_errmsg = '';
    START TRANSACTION;
        CALL sp_create_purchase_order(
            1, 1,
            '[{"id":1,"qty":2,"cost":100000},{"id":2,"qty":3,"cost":50000}]',
            v_id1, v_dec1
        );
        SELECT COUNT(*) INTO v_cnt1 FROM CONTAINS_INGREDIENT WHERE POID = v_id1;
        SELECT POCode INTO v_str1 FROM PURCHASE_ORDER WHERE POID = v_id1;
    ROLLBACK;

    INSERT INTO tmp_test_report VALUES (
        'T05_5', '05_stored_procedures_functions.sql', 'L466-L528 (L504-L507)',
        'sp_create_purchase_order: vòng lặp WHILE bóc JSON tạo 2 dòng = 350,000đ',
        IF(v_has_err = 0 AND v_dec1 = 350000 AND v_cnt1 = 2, 'PASS', 'FAIL'),
        CONCAT('POCode=', COALESCE(v_str1, 'NULL'), ' | Lines=', v_cnt1, ' | Total=', v_dec1)
    );

    -- T05_6: sp_cancel_order (L540-L584) — chặn đơn Paid, cho hủy đơn Open
    SET v_has_err = 0; SET v_errmsg = '';
    START TRANSACTION;
        -- Đơn #1 đã Paid -> phải từ chối hủy (L568-L569)
        CALL sp_cancel_order(1, 'Test hủy đơn đã trả tiền', v_str1);
        -- Tạo đơn Open tạm -> phải hủy thành công (L578-L582)
        INSERT INTO ORDER_TICKET (CustomerID, TableID, WaiterID, Status, TotalAmount)
        VALUES (1, 1, 3, 'Open', 50000);
        SET v_id1 = LAST_INSERT_ID();
        CALL sp_cancel_order(v_id1, 'Khách đổi ý', v_str2);
    ROLLBACK;

    INSERT INTO tmp_test_report VALUES (
        'T05_6', '05_stored_procedures_functions.sql', 'L540-L584 (L569, L582)',
        'sp_cancel_order: chặn hủy đơn Paid & cho phép hủy đơn Open',
        IF(v_has_err = 0 AND v_str1 LIKE '%Không thể hủy%' AND v_str2 LIKE '%thành công%', 'PASS', 'FAIL'),
        CONCAT('Paid(#1): ', LEFT(v_str1, 45), ' | Open: ', v_str2)
    );

    -- ========================================================================
    -- FILE 5: 06_triggers.sql (11 Trigger tự động & bảo vệ nghiệp vụ)
    -- ========================================================================

    -- T06_1: Đủ 11 Trigger đã đăng ký trong restaurant_cafe_db
    SELECT COUNT(*) INTO v_cnt1
    FROM information_schema.TRIGGERS
    WHERE TRIGGER_SCHEMA = 'restaurant_cafe_db';

    INSERT INTO tmp_test_report VALUES (
        'T06_1', '06_triggers.sql', 'L29-L360',
        'Đã đăng ký đầy đủ 11 Trigger trong restaurant_cafe_db',
        IF(v_cnt1 = 11, 'PASS', 'FAIL'),
        CONCAT('Số Trigger hiện có = ', v_cnt1)
    );

    -- T06_2: Trigger BEFORE INSERT tự sinh mã EMP/MENU & chặn Cost > Price (L29-L74)
    SET v_has_err = 0; SET v_errmsg = '';
    START TRANSACTION;
        INSERT INTO EMPLOYEE (EmployeeCode, FullName, Gender, Salary, HireDate, Status)
        VALUES (NULL, 'NV Test Trigger', 'Male', 9000000, '2026-01-01', 'Active');
        SELECT EmployeeCode INTO v_str1 FROM EMPLOYEE WHERE EmployeeID = LAST_INSERT_ID();

        INSERT INTO MENU_ITEM (ItemCode, CategoryID, ItemName, Price, Cost, Status)
        VALUES (NULL, 5, 'Món Test Trigger', 50000, 20000, 'Available');
        SELECT ItemCode INTO v_str2 FROM MENU_ITEM WHERE ItemID = LAST_INSERT_ID();
    ROLLBACK;

    -- Negative test: Cost > Price (trg_menu_item_before_insert L70-L73)
    SET v_has_err = 0; SET v_errmsg = '';
    START TRANSACTION;
        INSERT INTO MENU_ITEM (ItemCode, CategoryID, ItemName, Price, Cost, Status)
        VALUES (NULL, 5, 'Món Lỗ Vốn', 20000, 50000, 'Available');
    ROLLBACK;

    INSERT INTO tmp_test_report VALUES (
        'T06_2', '06_triggers.sql', 'L29-L74 (L37, L62, L72)',
        'Trigger BEFORE INSERT tự sinh mã EMP/MENU & chặn Cost > Price',
        IF(v_str1 LIKE 'EMP%' AND v_str2 LIKE 'MENU%' AND v_has_err = 1, 'PASS', 'FAIL'),
        CONCAT('AutoCode: ', v_str1, ', ', v_str2, ' | Chặn Cost>Price: ', LEFT(v_errmsg, 50))
    );

    -- T06_3: 3 Trigger đồng bộ ORDER_TICKET.TotalAmount khi Insert / Update đổi đơn / Delete
    SET v_has_err = 0; SET v_errmsg = '';
    START TRANSACTION;
        INSERT INTO ORDER_TICKET (CustomerID, TableID, WaiterID, Status, TotalAmount) VALUES (1, 1, 3, 'Open', 0);
        SET v_id1 = LAST_INSERT_ID();
        INSERT INTO ORDER_TICKET (CustomerID, TableID, WaiterID, Status, TotalAmount) VALUES (1, 2, 3, 'Open', 0);
        SET v_id2 = LAST_INSERT_ID();

        -- 1) INSERT ORDER_LINE -> O1 = 100,000 (L144-L155)
        INSERT INTO ORDER_LINE (OrderID, LineNo, ItemID, Quantity, UnitPrice) VALUES (v_id1, 1, 1, 2, 50000);
        SELECT TotalAmount INTO v_dec1 FROM ORDER_TICKET WHERE OrderID = v_id1;

        -- 2) UPDATE đổi sang O2 & SL=3 -> O1 = 0, O2 = 150,000 (L164-L186, nhánh L169)
        UPDATE ORDER_LINE SET OrderID = v_id2, Quantity = 3 WHERE OrderID = v_id1 AND LineNo = 1;
        SELECT TotalAmount INTO v_dec2 FROM ORDER_TICKET WHERE OrderID = v_id2;

        -- 3) DELETE ORDER_LINE -> O2 = 0 (L195-L206)
        DELETE FROM ORDER_LINE WHERE OrderID = v_id2 AND LineNo = 1;
        SELECT TotalAmount INTO v_dec3 FROM ORDER_TICKET WHERE OrderID = v_id2;
    ROLLBACK;

    INSERT INTO tmp_test_report VALUES (
        'T06_3', '06_triggers.sql', 'L144-L206 (L169)',
        '3 Trigger ORDER_LINE đồng bộ TotalAmount khi Insert / Update đổi đơn / Delete',
        IF(v_has_err = 0 AND v_dec1 = 100000 AND v_dec2 = 150000 AND v_dec3 = 0, 'PASS', 'FAIL'),
        CONCAT('AfterIns=', v_dec1, ' -> AfterUpd(O2)=', v_dec2, ' -> AfterDel(O2)=', v_dec3)
    );

    -- T06_4: Negative Test Trigger kiểm soát lương (trg_employee_salary_before_update L225-L269)
    SET v_has_err = 0; SET v_errmsg = '';
    START TRANSACTION;
        -- Hạ lương Manager (EmployeeID=1) xuống 1,000,000 -> phải bị chặn tại L257-L259
        UPDATE EMPLOYEE SET Salary = 1000000 WHERE EmployeeID = 1;
    ROLLBACK;

    INSERT INTO tmp_test_report VALUES (
        'T06_4', '06_triggers.sql', 'L225-L269 (L259)',
        '[Negative] Trigger chặn hạ lương Manager <= lương nhân viên thường',
        IF(v_has_err = 1, 'PASS', 'FAIL'),
        IF(v_has_err = 1, CONCAT('Đã chặn đúng: ', LEFT(v_errmsg, 90)), 'LỖI: Không chặn được hạ lương Manager!')
    );

    -- T06_5: Trigger INVOICE tự sinh mã INV & tự đổi ORDER_TICKET.Status -> Paid
    SET v_has_err = 0; SET v_errmsg = '';
    START TRANSACTION;
        INSERT INTO ORDER_TICKET (CustomerID, TableID, WaiterID, Status, TotalAmount) VALUES (1, 1, 3, 'Open', 100000);
        SET v_id1 = LAST_INSERT_ID();

        INSERT INTO INVOICE (InvoiceNumber, OrderID, CashierID, InvoiceDate, SubTotal, DiscountAmount, TaxAmount, FinalAmount, PaymentMethod, PaymentStatus)
        VALUES (NULL, v_id1, 2, NOW(), 100000, 0, 10000, 110000, 'QR', 'Paid');

        SELECT InvoiceNumber INTO v_str1 FROM INVOICE WHERE OrderID = v_id1;
        SELECT Status        INTO v_str2 FROM ORDER_TICKET WHERE OrderID = v_id1;
    ROLLBACK;

    INSERT INTO tmp_test_report VALUES (
        'T06_5', '06_triggers.sql', 'L84-L104, L316-L325',
        'Trigger INVOICE tự sinh mã INV & tự động đổi ORDER_TICKET.Status -> Paid',
        IF(v_has_err = 0 AND v_str1 LIKE 'INV%' AND v_str2 = 'Paid', 'PASS', 'FAIL'),
        CONCAT('InvoiceNo=', COALESCE(v_str1, 'NULL'), ' | OrderStatus=', COALESCE(v_str2, 'NULL'))
    );

    -- T06_6: Trigger PO -> Received tự cộng kho (+10) & chống cộng trùng khi sửa lại Note
    SET v_has_err = 0; SET v_errmsg = '';
    START TRANSACTION;
        SELECT StockQuantity INTO v_dec1 FROM INGREDIENT WHERE IngredientID = 1;

        INSERT INTO PURCHASE_ORDER (POCode, SupplierID, CreatedBy, OrderDate, Status, TotalAmount)
        VALUES (NULL, 1, 1, DATE_SUB(NOW(), INTERVAL 1 HOUR), 'Pending', 2200000);
        SET v_id1 = LAST_INSERT_ID();
        INSERT INTO CONTAINS_INGREDIENT (POID, IngredientID, QuantityOrdered, UnitCost)
        VALUES (v_id1, 1, 10.00, 220000);

        -- Lần 1: Pending -> Received => cộng +10 vào kho
        UPDATE PURCHASE_ORDER SET Status = 'Received', ReceivedDate = NOW() WHERE POID = v_id1;
        SELECT StockQuantity INTO v_dec2 FROM INGREDIENT WHERE IngredientID = 1;

        -- Lần 2: Sửa Note khi đã là Received => KHÔNG cộng trùng (L341)
        UPDATE PURCHASE_ORDER SET Note = 'Sửa ghi chú sau khi nhận' WHERE POID = v_id1;
        SELECT StockQuantity INTO v_dec3 FROM INGREDIENT WHERE IngredientID = 1;
    ROLLBACK;

    INSERT INTO tmp_test_report VALUES (
        'T06_6', '06_triggers.sql', 'L336-L360 (L341)',
        'Trigger PO -> Received tự cộng kho (+10) & không cộng trùng khi sửa PO',
        IF(v_has_err = 0 AND (v_dec2 - v_dec1) = 10.00 AND v_dec3 = v_dec2, 'PASS', 'FAIL'),
        CONCAT('Trước=', v_dec1, ' -> Sau Received=', v_dec2, ' -> Sửa lại Note=', v_dec3)
    );

    -- ========================================================================
    -- FILE 6: 07_views.sql (8 Khung nhìn)
    -- ========================================================================

    -- T07_1: Đủ 8 View và chạy SELECT thực tế không lỗi trên cả 8 View (L23-L216)
    SET v_has_err = 0; SET v_errmsg = '';
    SELECT COUNT(*) INTO v_cnt1 FROM information_schema.VIEWS WHERE TABLE_SCHEMA = 'restaurant_cafe_db';
    SELECT
        (SELECT COUNT(*) FROM v_employee_with_role)      +
        (SELECT COUNT(*) FROM v_order_summary)           +
        (SELECT COUNT(*) FROM v_invoice_full)            +
        (SELECT COUNT(*) FROM v_menu_with_tags)          +
        (SELECT COUNT(*) FROM v_monthly_revenue_summary) +
        (SELECT COUNT(*) FROM v_low_stock_alert)         +
        (SELECT COUNT(*) FROM v_top_selling_items)       +
        (SELECT COUNT(*) FROM v_employee_shift_summary)  INTO v_cnt2;

    INSERT INTO tmp_test_report VALUES (
        'T07_1', '07_views.sql', 'L23-L216',
        'Đủ 8 View và cả 8 View chạy SELECT thành công không lỗi cột/schema',
        IF(v_has_err = 0 AND v_cnt1 = 8 AND v_cnt2 > 0, 'PASS', 'FAIL'),
        CONCAT('Số View=', v_cnt1, ' | Tổng dòng đọc từ 8 View=', v_cnt2, IF(v_has_err = 1, CONCAT(' | Err:', v_errmsg), ''))
    );

    -- ========================================================================
    -- FILE 7: 08_queries.sql (JOIN nhiều bảng, Subquery, Báo cáo)
    -- ========================================================================

    -- T08_1: Chạy kiểm chứng các truy vấn đại diện của 08_queries.sql
    SET v_has_err = 0; SET v_errmsg = '';
    -- JOIN 4 bảng (L57-L68)
    SELECT COUNT(*) INTO v_cnt1 FROM (
        SELECT z.ZoneID, SUM(inv.FinalAmount) AS Rev
        FROM ZONE z
        JOIN DINING_TABLE dt ON dt.ZoneID = z.ZoneID
        JOIN ORDER_TICKET ot ON ot.TableID = dt.TableID
        JOIN INVOICE inv     ON inv.OrderID = ot.OrderID
        WHERE inv.PaymentStatus = 'Paid'
        GROUP BY z.ZoneID
    ) t1;
    -- Subquery NOT EXISTS (L210-L216)
    SELECT COUNT(*) INTO v_cnt2 FROM CUSTOMER c WHERE NOT EXISTS (SELECT 1 FROM ORDER_TICKET o WHERE o.CustomerID = c.CustomerID);
    -- Subquery lương > TB (L224-L229)
    SELECT COUNT(*) INTO v_cnt3 FROM EMPLOYEE WHERE Salary > (SELECT AVG(Salary) FROM EMPLOYEE);

    INSERT INTO tmp_test_report VALUES (
        'T08_1', '08_queries.sql', 'L57-L68, L210-L229',
        'Các truy vấn JOIN 4 bảng, Subquery NOT EXISTS & AVG(Salary) chạy chính xác',
        IF(v_has_err = 0 AND v_cnt1 > 0 AND v_cnt3 > 0, 'PASS', 'FAIL'),
        CONCAT('Khu vực có DT=', v_cnt1, ' | Khách chưa đặt=', v_cnt2, ' | NV lương>TB=', v_cnt3)
    );

    -- ========================================================================
    -- FILE 8: 09_kitchen_recipes_payment.sql (Vai trò Bếp & Công thức nguyên liệu)
    -- ========================================================================

    -- T09_1: Kiểm tra Role Kitchen & tài khoản kitchen_lan liên kết bảng KITCHEN (L19-L54)
    SELECT COUNT(*) INTO v_cnt1
    FROM USER_ACCOUNT u
    JOIN KITCHEN k ON k.EmployeeID = u.EmployeeID
    WHERE u.Username = 'kitchen_lan' AND u.Role = 'Kitchen';

    INSERT INTO tmp_test_report VALUES (
        'T09_1', '09_kitchen_recipes_payment.sql', 'L19-L54',
        'Vai trò Kitchen & tài khoản kitchen_lan liên kết đúng bảng KITCHEN',
        IF(v_cnt1 = 1, 'PASS', 'FAIL'),
        CONCAT('Số tài khoản kitchen_lan hợp lệ = ', v_cnt1)
    );

    -- T09_2: Kiểm tra 100% món trong MENU_ITEM đã có công thức nguyên liệu (L57-L121)
    SELECT COUNT(*) INTO v_cnt1
    FROM MENU_ITEM m
    WHERE NOT EXISTS (SELECT 1 FROM REQUIRES_INGREDIENT r WHERE r.ItemID = m.ItemID);

    INSERT INTO tmp_test_report VALUES (
        'T09_2', '09_kitchen_recipes_payment.sql', 'L57-L121 (L119)',
        'Độ phủ định mức kho: 0 món trong MENU_ITEM bị thiếu công thức',
        IF(v_cnt1 = 0, 'PASS', 'FAIL'),
        CONCAT('Số món thiếu công thức = ', v_cnt1)
    );

    -- ========================================================================
    -- FILE 9: 10_upgrade_features.sql (Đặt bàn, Kho, OrderNo 1..100, Chấm công)
    -- ========================================================================

    -- T10_1: Kiểm tra 3 bảng mới ATTENDANCE, ACCOUNT_TERMINATION, SYSTEM_SETTING (L49-L95)
    SELECT COUNT(*) INTO v_cnt1
    FROM information_schema.TABLES
    WHERE TABLE_SCHEMA = 'restaurant_cafe_db'
      AND TABLE_NAME IN ('ATTENDANCE', 'ACCOUNT_TERMINATION', 'SYSTEM_SETTING');
    SELECT COUNT(*) INTO v_cnt2 FROM SYSTEM_SETTING;
    SELECT COUNT(*) INTO v_cnt3 FROM ATTENDANCE;

    INSERT INTO tmp_test_report VALUES (
        'T10_1', '10_upgrade_features.sql', 'L49-L95, L212',
        '3 bảng nâng cấp vận hành (ATTENDANCE, ACCOUNT_TERMINATION, SYSTEM_SETTING)',
        IF(v_cnt1 = 3 AND v_cnt2 > 0 AND v_cnt3 > 0, 'PASS', 'FAIL'),
        CONCAT('Bảng mới=', v_cnt1, '/3 | Settings=', v_cnt2, ' | Dòng chấm công=', v_cnt3)
    );

    -- T10_2: Kiểm tra cột đặt bàn, tồn tối đa kho & OrderNo quay vòng 1..100 (L33-L42, L165-L191)
    SELECT COUNT(*) INTO v_cnt1 FROM DINING_TABLE WHERE BookingName IS NOT NULL;
    SELECT COUNT(*) INTO v_cnt2 FROM ORDER_TICKET WHERE OrderNo IS NULL OR OrderNo NOT BETWEEN 1 AND 100;
    SELECT COUNT(*) INTO v_cnt3 FROM INGREDIENT WHERE MaxStockLevel > 0;

    INSERT INTO tmp_test_report VALUES (
        'T10_2', '10_upgrade_features.sql', 'L33-L42, L165-L191',
        'Đặt bàn mẫu, MaxStockLevel nguyên liệu & OrderNo quay vòng 1..100 hợp lệ',
        IF(v_cnt1 >= 2 AND v_cnt2 = 0 AND v_cnt3 > 0, 'PASS', 'FAIL'),
        CONCAT('Bàn đã đặt=', v_cnt1, ' | Đơn lỗi OrderNo=', v_cnt2, ' | NL có MaxStock=', v_cnt3)
    );

    -- ========================================================================
    -- FILE 10: run_all.sql (Đối soát tổng thể toàn bộ đối tượng CSDL - L59-L71)
    -- ========================================================================

    SELECT COUNT(*) INTO v_cnt1 FROM information_schema.TABLES   WHERE TABLE_SCHEMA   = 'restaurant_cafe_db' AND TABLE_TYPE = 'BASE TABLE';
    SELECT COUNT(*) INTO v_cnt2 FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA = 'restaurant_cafe_db';
    SELECT COUNT(*) INTO v_cnt3 FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA = 'restaurant_cafe_db' AND ROUTINE_NAME <> 'sp_verify_restaurant_cafe_db';
    SELECT COUNT(*) INTO v_cnt4 FROM information_schema.VIEWS    WHERE TABLE_SCHEMA   = 'restaurant_cafe_db';

    INSERT INTO tmp_test_report VALUES (
        'T_ALL', 'run_all.sql', 'L22-L71',
        'Tổng kiểm đối tượng sau run_all: >=28 Bảng, 11 Triggers, 10 Routines, 8 Views',
        IF(v_cnt1 >= 28 AND v_cnt2 = 11 AND v_cnt3 >= 10 AND v_cnt4 = 8, 'PASS', 'FAIL'),
        CONCAT('Tables=', v_cnt1, ' | Triggers=', v_cnt2, ' | Routines=', v_cnt3, ' | Views=', v_cnt4)
    );

END$$
DELIMITER ;

-- 3. Thực thi toàn bộ bộ test & dọn sạch thủ tục tạm
CALL sp_verify_restaurant_cafe_db();
DROP PROCEDURE IF EXISTS sp_verify_restaurant_cafe_db;

-- ============================================================================
-- 4. XUẤT BẢNG BÁO CÁO KẾT QUẢ KIỂM THỬ (TRÌNH CHIẾU CHO GIẢNG VIÊN)
-- ============================================================================

-- 4.1. Tổng hợp nhanh PASS / FAIL
SELECT
    'restaurant_cafe_db'                    AS DatabaseGoc,
    COUNT(*)                                AS TongSoTestCase,
    SUM(Status = 'PASS')                    AS SoTestPASS,
    SUM(Status = 'FAIL')                    AS SoTestFAIL,
    CASE WHEN SUM(Status = 'FAIL') = 0
         THEN 'TAT CA 10 FILE SQL GOC HOAT DONG TOT 100%'
         ELSE 'CO LOI - XEM CHI TIET BEN DUOI'
    END                                     AS KetLuanTongQuat
FROM tmp_test_report;

-- 4.2. Chi tiết từng file .sql & số dòng code tương ứng
SELECT TestID, SqlFile, CodeLines, TestCase, Status, ActualDetail
FROM tmp_test_report
ORDER BY CASE WHEN TestID = 'T_ALL' THEN 'ZZZ' ELSE TestID END;

-- ============================================================================
-- 5. DEMO TRỰC QUAN THÊM (SP TRẢ BẢNG & PHÂN QUYỀN sManager)
-- ============================================================================
CALL sp_get_top_selling_items(5);             -- 05_stored_procedures_functions.sql (L282-L312)
CALL sp_get_low_stock_ingredients();          -- 05_stored_procedures_functions.sql (L427-L449)
SHOW GRANTS FOR 'sManager'@'localhost';       -- 04_create_user_smanager.sql (L67)