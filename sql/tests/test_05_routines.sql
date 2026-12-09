-- =====================================================================
-- test_05_routines.sql — KIỂM THỬ 05_stored_procedures_functions.sql
--
-- File 05 tạo 4 FUNCTION + 6 PROCEDURE.
-- Test này chứng minh:
--   (1) Đủ 4 hàm, 6 thủ tục và đúng loại
--   (2) Mỗi hàm trả đúng kết quả (so sánh với câu SELECT độc lập)
--   (3) Tham số sai bị chặn bằng SIGNAL (mã lỗi 45000)
--   (4) Mỗi thủ tục chạy được và tạo đúng dữ liệu
-- Mọi thay đổi nằm trong TRANSACTION + ROLLBACK.
-- =====================================================================

SET NAMES utf8mb4;
USE restaurant_cafe_db;

START TRANSACTION;

-- ---------------------------------------------------------------------
-- 1. Đủ bộ hàm/thủ tục
-- ---------------------------------------------------------------------
SET @fn := (SELECT COUNT(*) FROM information_schema.ROUTINES
             WHERE ROUTINE_SCHEMA = 'restaurant_cafe_db' AND ROUTINE_TYPE = 'FUNCTION');
CALL sp_test_assert('05', 'Có đủ 4 FUNCTION', @fn = 4, CONCAT('Thực tế = ', @fn));

SET @sp := (SELECT COUNT(*) FROM information_schema.ROUTINES
             WHERE ROUTINE_SCHEMA = 'restaurant_cafe_db' AND ROUTINE_TYPE = 'PROCEDURE'
               AND ROUTINE_NAME LIKE 'sp\_%');
CALL sp_test_assert('05', 'Có đủ 6 PROCEDURE (sp_...)', @sp >= 6, CONCAT('Thực tế = ', @sp));

SET @names := (SELECT COUNT(*) FROM information_schema.ROUTINES
                WHERE ROUTINE_SCHEMA = 'restaurant_cafe_db'
                  AND ROUTINE_NAME IN (
                      'fn_calculate_order_total','fn_get_employee_shift_count',
                      'fn_check_low_stock','fn_get_employee_payroll',
                      'sp_calculate_monthly_revenue','sp_get_top_selling_items',
                      'sp_apply_promotion_to_order','sp_get_low_stock_ingredients',
                      'sp_create_purchase_order','sp_cancel_order'));
CALL sp_test_assert('05', 'Đúng tên 10 routine theo tài liệu', @names = 10,
    CONCAT('Khớp = ', @names, '/10'));

SET @params := (SELECT COUNT(*) FROM information_schema.PARAMETERS
                 WHERE SPECIFIC_SCHEMA = 'restaurant_cafe_db'
                   AND SPECIFIC_NAME = 'sp_calculate_monthly_revenue'
                   AND PARAMETER_MODE = 'OUT');
CALL sp_test_assert('05', 'sp_calculate_monthly_revenue có 3 tham số OUT',
    @params = 3, CONCAT('Thực tế = ', @params));

-- ---------------------------------------------------------------------
-- 2. F1 — fn_calculate_order_total
-- ---------------------------------------------------------------------
SET @o := (SELECT OrderID FROM ORDER_LINE GROUP BY OrderID ORDER BY OrderID LIMIT 1);
SET @expected := (SELECT COALESCE(SUM(Quantity * UnitPrice), 0)
                    FROM ORDER_LINE WHERE OrderID = @o);
SET @actual := fn_calculate_order_total(@o);
CALL sp_test_assert('05', 'fn_calculate_order_total khớp SUM(Quantity*UnitPrice)',
    ABS(@actual - @expected) < 0.01,
    CONCAT('Đơn ', @o, ': hàm = ', @actual, ', SELECT = ', @expected));

SET @zero := fn_calculate_order_total((SELECT MAX(OrderID) + 1000 FROM ORDER_TICKET));
CALL sp_test_assert('05', 'fn_calculate_order_total trả 0 cho đơn không có dòng',
    @zero = 0, CONCAT('Giá trị = ', @zero));

CALL sp_test_expect_error('05', 'fn_calculate_order_total chặn OrderID = 0',
    'SELECT fn_calculate_order_total(0)');
CALL sp_test_expect_error('05', 'fn_calculate_order_total chặn OrderID NULL',
    'SELECT fn_calculate_order_total(NULL)');

-- ---------------------------------------------------------------------
-- 3. F2 — fn_get_employee_shift_count
-- ---------------------------------------------------------------------
SET @emp := (SELECT EmployeeID FROM WORK_SHIFT GROUP BY EmployeeID ORDER BY COUNT(*) DESC LIMIT 1);
SET @expected := (SELECT COUNT(*) FROM WORK_SHIFT
                   WHERE EmployeeID = @emp
                     AND MONTH(ShiftDate) = 11
                     AND YEAR(ShiftDate) = YEAR(CURRENT_DATE));
SET @actual := fn_get_employee_shift_count(@emp, 11);
CALL sp_test_assert('05', 'fn_get_employee_shift_count đếm đúng số ca tháng 11',
    @actual = @expected, CONCAT('Nhân viên ', @emp, ': hàm = ', @actual, ', SELECT = ', @expected));

SET @actual12 := fn_get_employee_shift_count(@emp, 12);
SET @expected12 := (SELECT COUNT(*) FROM WORK_SHIFT
                     WHERE EmployeeID = @emp
                       AND MONTH(ShiftDate) = 12
                       AND YEAR(ShiftDate) = YEAR(CURRENT_DATE));
CALL sp_test_assert('05', 'fn_get_employee_shift_count tách đúng theo tháng',
    @actual12 = @expected12, CONCAT('Tháng 12: hàm = ', @actual12, ', SELECT = ', @expected12));

CALL sp_test_expect_error('05', 'fn_get_employee_shift_count chặn tháng 13',
    'SELECT fn_get_employee_shift_count(1, 13)');
CALL sp_test_expect_error('05', 'fn_get_employee_shift_count chặn EmployeeID âm',
    'SELECT fn_get_employee_shift_count(-1, 11)');

-- ---------------------------------------------------------------------
-- 4. F3 — fn_check_low_stock
-- ---------------------------------------------------------------------
SET @ing := (SELECT MIN(IngredientID) FROM INGREDIENT);
SET @expected := (SELECT IF(StockQuantity < MinStockLevel, 1, 0)
                    FROM INGREDIENT WHERE IngredientID = @ing);
SET @actual := fn_check_low_stock(@ing);
CALL sp_test_assert('05', 'fn_check_low_stock so sánh đúng tồn kho với mức tối thiểu',
    @actual = @expected, CONCAT('Nguyên liệu ', @ing, ': hàm = ', @actual, ', SELECT = ', @expected));

CALL sp_test_expect_error('05', 'fn_check_low_stock chặn nguyên liệu không tồn tại',
    'SELECT fn_check_low_stock(999999)');

-- ---------------------------------------------------------------------
-- 5. F4 — fn_get_employee_payroll
-- ---------------------------------------------------------------------
SET @w := (SELECT MIN(EmployeeID) FROM WAITER);
SET @base := (SELECT Salary FROM EMPLOYEE WHERE EmployeeID = @w);
SET @shift := (SELECT COALESCE(SUM(ws.HoursWorked * wa.HourlyRate), 0)
                 FROM WORK_SHIFT ws
                 JOIN WAITER wa ON wa.EmployeeID = ws.EmployeeID
                WHERE ws.EmployeeID = @w
                  AND MONTH(ws.ShiftDate) = 11
                  AND YEAR(ws.ShiftDate) = YEAR(CURRENT_DATE));
SET @actual := fn_get_employee_payroll(@w, 11);
CALL sp_test_assert('05', 'fn_get_employee_payroll = lương cơ bản + tiền ca waiter',
    ABS(@actual - (@base + @shift)) < 0.01,
    CONCAT('Waiter ', @w, ': hàm = ', @actual, ', tính tay = ', @base + @shift));

SET @mgr_pay := fn_get_employee_payroll((SELECT MIN(EmployeeID) FROM MANAGER), 11);
SET @mgr_base := (SELECT Salary FROM EMPLOYEE WHERE EmployeeID = (SELECT MIN(EmployeeID) FROM MANAGER));
CALL sp_test_assert('05', 'fn_get_employee_payroll của Manager = lương cơ bản (không có tiền ca)',
    ABS(@mgr_pay - @mgr_base) < 0.01, CONCAT('Hàm = ', @mgr_pay, ', lương = ', @mgr_base));

CALL sp_test_expect_error('05', 'fn_get_employee_payroll chặn tháng 0',
    'SELECT fn_get_employee_payroll(1, 0)');

-- ---------------------------------------------------------------------
-- 6. P1 — sp_calculate_monthly_revenue
-- ---------------------------------------------------------------------
CALL sp_calculate_monthly_revenue(11, 2026, @p_total, @p_count, @p_avg);
SET @expected := (SELECT COALESCE(SUM(FinalAmount), 0) FROM INVOICE
                   WHERE MONTH(InvoiceDate) = 11 AND YEAR(InvoiceDate) = 2026
                     AND PaymentStatus = 'Paid');
CALL sp_test_assert('05', 'sp_calculate_monthly_revenue trả đúng tổng doanh thu tháng 11/2026',
    ABS(@p_total - @expected) < 0.01,
    CONCAT('Thủ tục = ', @p_total, ', SELECT = ', @expected));

SET @expected_cnt := (SELECT COUNT(*) FROM INVOICE
                       WHERE MONTH(InvoiceDate) = 11 AND YEAR(InvoiceDate) = 2026
                         AND PaymentStatus = 'Paid');
CALL sp_test_assert('05', 'sp_calculate_monthly_revenue trả đúng số hóa đơn',
    @p_count = @expected_cnt, CONCAT('Thủ tục = ', @p_count, ', SELECT = ', @expected_cnt));

CALL sp_test_expect_error('05', 'sp_calculate_monthly_revenue chặn tháng 13',
    'CALL sp_calculate_monthly_revenue(13, 2026, @a, @b, @c)');
CALL sp_test_expect_error('05', 'sp_calculate_monthly_revenue chặn năm 1999',
    'CALL sp_calculate_monthly_revenue(11, 1999, @a, @b, @c)');

-- ---------------------------------------------------------------------
-- 7. P2, P4 — thủ tục trả danh sách
-- ---------------------------------------------------------------------
CALL sp_test_expect_ok('05', 'sp_get_top_selling_items chạy được với 10 dòng',
    'CALL sp_get_top_selling_items(10)');
CALL sp_test_expect_ok('05', 'sp_get_top_selling_items tự dùng mặc định khi tham số NULL',
    'CALL sp_get_top_selling_items(NULL)');
CALL sp_test_expect_error('05', 'sp_get_top_selling_items chặn giới hạn > 100',
    'CALL sp_get_top_selling_items(500)');
CALL sp_test_expect_ok('05', 'sp_get_low_stock_ingredients chạy được',
    'CALL sp_get_low_stock_ingredients()');

-- ---------------------------------------------------------------------
-- 8. P3 — sp_apply_promotion_to_order
-- ---------------------------------------------------------------------
INSERT INTO ORDER_TICKET (CustomerID, TableID, WaiterID, Status, TotalAmount)
VALUES (NULL, NULL, NULL, 'Open', 500000);
SET @o_test := LAST_INSERT_ID();

CALL sp_apply_promotion_to_order(@o_test,
    (SELECT PromoID FROM PROMOTION WHERE PromoCode = 'WELCOME10'),
    @p_disc, @p_status);
CALL sp_test_assert('05', 'sp_apply_promotion_to_order giảm đúng 10% cho đơn 500.000',
    ABS(@p_disc - 50000) < 0.01, CONCAT('Giảm = ', @p_disc, ', trạng thái = ', @p_status));

SET @applied := (SELECT COUNT(*) FROM APPLIES_PROMO WHERE OrderID = @o_test);
CALL sp_test_assert('05', 'sp_apply_promotion_to_order ghi 1 dòng vào APPLIES_PROMO',
    @applied = 1, CONCAT('Số dòng = ', @applied));

CALL sp_apply_promotion_to_order(@o_test,
    (SELECT PromoID FROM PROMOTION WHERE PromoCode = 'WELCOME10'),
    @p_disc2, @p_status2);
CALL sp_test_assert('05', 'sp_apply_promotion_to_order không áp dụng 2 lần cùng khuyến mãi',
    @p_disc2 = 0 AND @p_status2 LIKE '%đã được áp dụng%',
    CONCAT('Giảm lần 2 = ', @p_disc2, ', trạng thái = ', @p_status2));

CALL sp_test_expect_error('05', 'sp_apply_promotion_to_order chặn đơn không tồn tại',
    'CALL sp_apply_promotion_to_order(999999, 1, @a, @b)');

-- ---------------------------------------------------------------------
-- 9. P5 — sp_create_purchase_order
-- ---------------------------------------------------------------------
SET @sup := (SELECT MIN(SupplierID) FROM SUPPLIER);
SET @creator := (SELECT MIN(EmployeeID) FROM MANAGER);

CALL sp_create_purchase_order(@sup, @creator,
    '[{"id": 1, "qty": 10, "cost": 30000}]', @p_po, @p_po_total);
CALL sp_test_assert('05', 'sp_create_purchase_order tính đúng tổng tiền phiếu nhập',
    ABS(@p_po_total - 300000) < 0.01, CONCAT('Tổng = ', @p_po_total));

SET @po_lines := (SELECT COUNT(*) FROM CONTAINS_INGREDIENT WHERE POID = @p_po);
SET @po_code := (SELECT POCode FROM PURCHASE_ORDER WHERE POID = @p_po);
CALL sp_test_assert('05', 'sp_create_purchase_order tạo dòng hàng và mã PO tự sinh',
    @po_lines = 1 AND @po_code LIKE 'PO%',
    CONCAT('Số dòng = ', @po_lines, ', mã = ', @po_code));

CALL sp_test_expect_error('05', 'sp_create_purchase_order chặn danh sách nguyên liệu rỗng',
    CONCAT('CALL sp_create_purchase_order(', @sup, ', ', @creator, ', ''[]'', @a, @b)'));
CALL sp_test_expect_error('05', 'sp_create_purchase_order chặn SupplierID = 0',
    'CALL sp_create_purchase_order(0, 1, ''[{"id":1,"qty":1,"cost":1}]'', @a, @b)');

-- ---------------------------------------------------------------------
-- 10. P6 — sp_cancel_order
-- ---------------------------------------------------------------------
INSERT INTO ORDER_TICKET (CustomerID, TableID, WaiterID, Status, TotalAmount)
VALUES (NULL, NULL, NULL, 'Open', 120000);
SET @o_cancel := LAST_INSERT_ID();

CALL sp_cancel_order(@o_cancel, 'Kiểm thử hủy đơn', @c_status);
SET @c_after := (SELECT Status FROM ORDER_TICKET WHERE OrderID = @o_cancel);
CALL sp_test_assert('05', 'sp_cancel_order đổi đơn sang Cancelled',
    @c_after = 'Cancelled', CONCAT('Trạng thái = ', @c_after, ', thông báo = ', @c_status));

CALL sp_cancel_order(@o_cancel, 'Hủy lần 2', @c_status2);
CALL sp_test_assert('05', 'sp_cancel_order báo đơn đã hủy trước đó',
    @c_status2 LIKE '%đã hủy trước đó%', CONCAT('Thông báo = ', @c_status2));

CALL sp_test_expect_error('05', 'sp_cancel_order chặn OrderID <= 0',
    'CALL sp_cancel_order(0, ''x'', @s)');

CALL sp_cancel_order(999999, 'x', @c_status3);
CALL sp_test_assert('05', 'sp_cancel_order báo đơn không tồn tại',
    @c_status3 LIKE '%không tồn tại%', CONCAT('Thông báo = ', @c_status3));

ROLLBACK;

-- ---------------------------------------------------------------------
-- KẾT QUẢ FILE 05
-- ---------------------------------------------------------------------
SELECT TestID, TestName, Status, Detail
  FROM _test_log WHERE FileName = '05' ORDER BY TestID;

SELECT CONCAT('test_05_routines: ',
              SUM(Status = 'PASS'), ' PASS / ',
              SUM(Status = 'FAIL'), ' FAIL / ',
              SUM(Status = 'SKIP'), ' SKIP') AS KetQua
  FROM _test_log WHERE FileName = '05';
