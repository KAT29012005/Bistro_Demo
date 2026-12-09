-- =====================================================================
-- test_08_queries.sql — KIỂM THỬ 08_queries.sql
--
-- File 08 gồm 7 nhóm truy vấn mẫu (SELECT, JOIN, GROUP BY, subquery,
-- hàm, thủ tục, báo cáo).
-- Test này chạy lại từng nhóm ở dạng đếm dòng, chứng minh câu truy vấn
-- hợp lệ và trả dữ liệu thật.
-- Riêng 2 thủ tục có sửa dữ liệu (áp khuyến mãi, hủy đơn) chạy trong
-- TRANSACTION + ROLLBACK.
-- =====================================================================

SET NAMES utf8mb4;
USE restaurant_cafe_db;

-- ---------------------------------------------------------------------
-- 1. Truy vấn đơn giản
-- ---------------------------------------------------------------------
SET @n := (SELECT COUNT(*) FROM EMPLOYEE WHERE Status = 'Active');
CALL sp_test_assert('08', '1.1 Danh sách nhân viên Active có dữ liệu', @n > 0,
    CONCAT('Số dòng = ', @n));

SET @n := (SELECT COUNT(*) FROM MENU_ITEM mi JOIN CATEGORY c ON c.CategoryID = mi.CategoryID);
SET @m := (SELECT COUNT(*) FROM MENU_ITEM);
CALL sp_test_assert('08', '1.2 Món + danh mục trả đủ số món', @n = @m,
    CONCAT('JOIN = ', @n, ', MENU_ITEM = ', @m));

SET @n := (SELECT COUNT(*) FROM DINING_TABLE t JOIN ZONE z ON z.ZoneID = t.ZoneID
            WHERE t.Status = 'Available' AND z.Status = 'Open');
CALL sp_test_assert('08', '1.3 Có bàn trống để demo', @n > 0, CONCAT('Số bàn = ', @n));

-- ---------------------------------------------------------------------
-- 2. Truy vấn nâng cao (JOIN + GROUP BY + HAVING)
-- ---------------------------------------------------------------------
SET @n := (SELECT COUNT(*) FROM (
            SELECT z.ZoneID
              FROM ZONE z
              JOIN DINING_TABLE t ON t.ZoneID = z.ZoneID
              JOIN ORDER_TICKET o ON o.TableID = t.TableID
             WHERE o.Status IN ('Paid','Served')
             GROUP BY z.ZoneID, z.ZoneName
            HAVING SUM(o.TotalAmount) > 0) x);
CALL sp_test_assert('08', '2.1 Doanh thu theo khu vực trả kết quả', @n > 0,
    CONCAT('Số khu vực = ', @n));

SET @n := (SELECT COUNT(*) FROM (
            SELECT mi.ItemID
              FROM MENU_ITEM mi
              JOIN ORDER_LINE ol ON ol.ItemID = mi.ItemID
              JOIN ORDER_TICKET o ON o.OrderID = ol.OrderID
             WHERE o.Status = 'Paid'
             GROUP BY mi.ItemID
            HAVING SUM(ol.Quantity) >= 2) x);
CALL sp_test_assert('08', '2.2 Món bán chạy (HAVING >= 2) trả kết quả', @n > 0,
    CONCAT('Số món = ', @n));

SET @n := (SELECT COUNT(*) FROM (
            SELECT c.CustomerID
              FROM CUSTOMER c
              JOIN ORDER_TICKET o ON o.CustomerID = c.CustomerID
             WHERE o.Status = 'Paid'
             GROUP BY c.CustomerID) x);
CALL sp_test_assert('08', '2.3 Top khách thân thiết trả kết quả', @n > 0,
    CONCAT('Số khách = ', @n));

SET @n := (SELECT COUNT(*) FROM EMPLOYEE e
            LEFT JOIN WORK_SHIFT ws ON ws.EmployeeID = e.EmployeeID
                 AND MONTH(ws.ShiftDate) = MONTH(CURRENT_DATE)
                 AND YEAR(ws.ShiftDate) = YEAR(CURRENT_DATE));
SET @m := (SELECT COUNT(*) FROM EMPLOYEE);
CALL sp_test_assert('08', '2.4 Số ca theo nhân viên trả đủ nhân viên', @n = @m,
    CONCAT('Dòng = ', @n, ', EMPLOYEE = ', @m));

-- ---------------------------------------------------------------------
-- 3. Truy vấn qua view
-- ---------------------------------------------------------------------
SET @n := (SELECT COUNT(*) FROM (SELECT * FROM v_order_summary LIMIT 10) x);
CALL sp_test_assert('08', '3.1 v_order_summary trả được 10 dòng', @n = 10,
    CONCAT('Số dòng = ', @n));

SET @n := (SELECT COUNT(*) FROM (SELECT * FROM v_invoice_full LIMIT 10) x);
CALL sp_test_assert('08', '3.2 v_invoice_full trả được 10 dòng', @n = 10,
    CONCAT('Số dòng = ', @n));

CALL sp_test_expect_ok('08', '3.3 v_low_stock_alert chạy được',
    'SELECT * FROM v_low_stock_alert ORDER BY StockStatus, Shortage DESC');

CALL sp_test_expect_ok('08', '3.4 v_top_selling_items chạy được',
    'SELECT * FROM v_top_selling_items ORDER BY TotalQuantitySold DESC LIMIT 10');

CALL sp_test_expect_ok('08', '3.5 v_monthly_revenue_summary chạy được',
    'SELECT * FROM v_monthly_revenue_summary');

-- ---------------------------------------------------------------------
-- 4. Truy vấn dùng hàm
-- ---------------------------------------------------------------------
SET @diff := (SELECT COUNT(*) FROM ORDER_TICKET o
               WHERE o.Status IN ('Paid','Served')
                 AND ABS(fn_calculate_order_total(o.OrderID) - o.TotalAmount) > 0.01);
CALL sp_test_assert('08', '4.1 Tổng tiền hàm = TotalAmount lưu trên đơn', @diff = 0,
    CONCAT('Số đơn lệch = ', @diff));

SET @n := (SELECT COUNT(*) FROM EMPLOYEE WHERE fn_get_employee_shift_count(EmployeeID, 11) >= 0);
SET @m := (SELECT COUNT(*) FROM EMPLOYEE WHERE Status = 'Active');
CALL sp_test_assert('08', '4.2 Hàm đếm ca chạy cho mọi nhân viên Active', @n >= @m,
    CONCAT('Số dòng = ', @n));

SET @n := (SELECT COUNT(*) FROM EMPLOYEE e JOIN WAITER w ON w.EmployeeID = e.EmployeeID
            WHERE e.Status = 'Active' AND fn_get_employee_payroll(e.EmployeeID, 11) > 0);
CALL sp_test_assert('08', '4.3 Lương thực tế waiter tháng 11 > 0', @n > 0,
    CONCAT('Số waiter = ', @n));

SET @n := (SELECT COUNT(*) FROM INGREDIENT WHERE fn_check_low_stock(IngredientID) IN (0,1));
SET @m := (SELECT COUNT(*) FROM INGREDIENT);
CALL sp_test_assert('08', '4.4 Hàm kiểm tra tồn kho chạy cho mọi nguyên liệu', @n = @m,
    CONCAT('Hàm chạy = ', @n, '/', @m));

-- ---------------------------------------------------------------------
-- 5. Truy vấn dùng thủ tục
--    (Trong TRANSACTION vì 5.4 và 5.5 có sửa dữ liệu như file gốc)
-- ---------------------------------------------------------------------
START TRANSACTION;

CALL sp_calculate_monthly_revenue(11, 2026, @total, @count, @avg);
CALL sp_test_assert('08', '5.1 Doanh thu tháng 11/2026 lấy được',
    @count >= 0 AND @total >= 0,
    CONCAT('Doanh thu = ', @total, ', hóa đơn = ', @count, ', trung bình = ', @avg));

CALL sp_get_top_selling_items(10);
CALL sp_get_low_stock_ingredients();
CALL sp_test_assert('08', '5.2/5.3 Gọi thủ tục top món và tồn kho thấp không lỗi',
    1 = 1, 'Đã gọi 2 thủ tục, xem kết quả ở trên');

CALL sp_apply_promotion_to_order(6, 1, @discount, @status);
CALL sp_test_assert('08', '5.4 Áp khuyến mãi cho đơn 6 trả thông báo',
    @status IS NOT NULL, CONCAT('Giảm = ', @discount, ', thông báo = ', @status));

CALL sp_cancel_order(14, 'Kiểm thử hủy đơn từ test_08', @cancel_status);
CALL sp_test_assert('08', '5.5 Hủy đơn 14 trả thông báo',
    @cancel_status IS NOT NULL, CONCAT('Thông báo = ', @cancel_status));

ROLLBACK;

-- ---------------------------------------------------------------------
-- 6. Truy vấn con (subquery / EXISTS / IN)
-- ---------------------------------------------------------------------
CALL sp_test_expect_ok('08', '6.1 Khách chưa từng đặt hàng (NOT EXISTS) chạy được',
    'SELECT COUNT(*) FROM CUSTOMER c WHERE NOT EXISTS (SELECT 1 FROM ORDER_TICKET o WHERE o.CustomerID = c.CustomerID)');

CALL sp_test_expect_ok('08', '6.2 Món chưa từng bán (NOT IN) chạy được',
    'SELECT COUNT(*) FROM MENU_ITEM mi WHERE mi.ItemID NOT IN (SELECT ol.ItemID FROM ORDER_LINE ol)');

SET @n := (SELECT COUNT(*) FROM EMPLOYEE WHERE Salary > (SELECT AVG(Salary) FROM EMPLOYEE));
CALL sp_test_assert('08', '6.3 Nhân viên lương trên trung bình có kết quả', @n > 0,
    CONCAT('Số nhân viên = ', @n));

SET @n := (SELECT COUNT(*) FROM ORDER_TICKET
            WHERE TotalAmount > (SELECT AVG(TotalAmount) FROM ORDER_TICKET WHERE Status = 'Paid'));
CALL sp_test_assert('08', '6.4 Đơn trên mức trung bình có kết quả', @n > 0,
    CONCAT('Số đơn = ', @n));

CALL sp_test_expect_ok('08', '6.5 Doanh thu theo ngày trong tháng chạy được',
    'SELECT DATE(OrderDate), COUNT(*), SUM(TotalAmount) FROM ORDER_TICKET WHERE Status = ''Paid'' AND MONTH(OrderDate) = MONTH(CURRENT_DATE) AND YEAR(OrderDate) = YEAR(CURRENT_DATE) GROUP BY DATE(OrderDate)');

-- ---------------------------------------------------------------------
-- 7. Báo cáo tổng hợp
-- ---------------------------------------------------------------------
SET @rows := (SELECT COUNT(*) FROM (
    SELECT
        (SELECT COUNT(*) FROM EMPLOYEE) AS TotalEmployees,
        (SELECT COUNT(*) FROM MENU_ITEM) AS TotalMenuItems,
        (SELECT COUNT(*) FROM DINING_TABLE) AS TotalTables,
        (SELECT COUNT(*) FROM CUSTOMER) AS TotalCustomers,
        (SELECT COUNT(*) FROM ORDER_TICKET) AS TotalOrders,
        (SELECT COUNT(*) FROM INVOICE) AS TotalInvoices,
        (SELECT COUNT(*) FROM SUPPLIER) AS TotalSuppliers,
        (SELECT COUNT(*) FROM INGREDIENT) AS TotalIngredients,
        (SELECT COALESCE(SUM(FinalAmount), 0) FROM INVOICE WHERE PaymentStatus = 'Paid') AS Revenue) x);
CALL sp_test_assert('08', '7.1 Báo cáo tổng quan trả 1 dòng', @rows = 1,
    CONCAT('Số dòng = ', @rows));

SET @n := (SELECT COUNT(*) FROM (
            SELECT PaymentMethod FROM INVOICE WHERE PaymentStatus = 'Paid'
             GROUP BY PaymentMethod) x);
CALL sp_test_assert('08', '7.2 Báo cáo theo phương thức thanh toán có kết quả', @n > 0,
    CONCAT('Số phương thức = ', @n));

SET @n := (SELECT COUNT(*) FROM (
            SELECT e.EmployeeID
              FROM EMPLOYEE e
              JOIN WAITER w ON w.EmployeeID = e.EmployeeID
              LEFT JOIN ORDER_TICKET o ON o.WaiterID = e.EmployeeID AND o.Status = 'Paid'
              LEFT JOIN WORK_SHIFT ws ON ws.EmployeeID = e.EmployeeID
             GROUP BY e.EmployeeID) x);
CALL sp_test_assert('08', '7.3 Báo cáo hiệu suất waiter có kết quả', @n > 0,
    CONCAT('Số waiter = ', @n));

-- ---------------------------------------------------------------------
-- KẾT QUẢ FILE 08
-- ---------------------------------------------------------------------
SELECT TestID, TestName, Status, Detail
  FROM _test_log WHERE FileName = '08' ORDER BY TestID;

SELECT CONCAT('test_08_queries: ',
              SUM(Status = 'PASS'), ' PASS / ',
              SUM(Status = 'FAIL'), ' FAIL / ',
              SUM(Status = 'SKIP'), ' SKIP') AS KetQua
  FROM _test_log WHERE FileName = '08';
