-- =====================================================================
-- test_07_views.sql — KIỂM THỬ 07_views.sql
--
-- File 07 tạo 8 view cho báo cáo và màn hình ứng dụng.
-- Test này chứng minh:
--   (1) Đủ 8 view, định nghĩa hợp lệ
--   (2) Mỗi view trả đúng số dòng như câu SELECT gốc
--   (3) Cột tính toán trong view đúng công thức
--   (4) View nối nhiều bảng không làm mất dòng (dùng LEFT JOIN đúng chỗ)
-- File này CHỈ ĐỌC.
-- =====================================================================

SET NAMES utf8mb4;
USE restaurant_cafe_db;

-- ---------------------------------------------------------------------
-- 1. Đủ 8 view theo tài liệu
-- ---------------------------------------------------------------------
SET @v := (SELECT COUNT(*) FROM information_schema.VIEWS
            WHERE TABLE_SCHEMA = 'restaurant_cafe_db'
              AND TABLE_NAME IN (
                  'v_employee_with_role','v_order_summary','v_invoice_full',
                  'v_menu_with_tags','v_monthly_revenue_summary','v_low_stock_alert',
                  'v_top_selling_items','v_employee_shift_summary'));
CALL sp_test_assert('07', 'Đủ 8 view theo tài liệu', @v = 8, CONCAT('Khớp = ', @v, '/8'));

SET @invalid := (SELECT COUNT(*) FROM information_schema.VIEWS
                  WHERE TABLE_SCHEMA = 'restaurant_cafe_db'
                    AND TABLE_NAME LIKE 'v\_%'
                    AND VIEW_DEFINITION IS NULL);
CALL sp_test_assert('07', 'Mọi view có định nghĩa hợp lệ (không lỗi)', @invalid = 0,
    CONCAT('Số view lỗi = ', @invalid));

-- ---------------------------------------------------------------------
-- 2. V1 — v_employee_with_role: đủ mọi nhân viên, có vai trò
-- ---------------------------------------------------------------------
SET @c_v := (SELECT COUNT(*) FROM v_employee_with_role);
SET @c_t := (SELECT COUNT(*) FROM EMPLOYEE);
CALL sp_test_assert('07', 'V1 v_employee_with_role trả đủ số nhân viên',
    @c_v = @c_t, CONCAT('View = ', @c_v, ', EMPLOYEE = ', @c_t));

SET @no_role := (SELECT COUNT(*) FROM v_employee_with_role WHERE Role IS NULL);
CALL sp_test_assert('07', 'V1 gán vai trò cho mọi nhân viên (không NULL)',
    @no_role = 0, CONCAT('Số dòng thiếu vai trò = ', @no_role));

SET @mgr_role := (SELECT COUNT(*) FROM v_employee_with_role WHERE Role LIKE 'Manager%');
CALL sp_test_assert('07', 'V1 hiển thị đúng vai trò Manager',
    @mgr_role = (SELECT COUNT(*) FROM MANAGER),
    CONCAT('View = ', @mgr_role, ', MANAGER = ', (SELECT COUNT(*) FROM MANAGER)));

-- ---------------------------------------------------------------------
-- 3. V2 — v_order_summary: đủ đơn, có dòng món, có khách/bàn mặc định
-- ---------------------------------------------------------------------
SET @c_v := (SELECT COUNT(*) FROM v_order_summary);
SET @c_t := (SELECT COUNT(*) FROM ORDER_TICKET);
CALL sp_test_assert('07', 'V2 v_order_summary trả đủ số đơn hàng',
    @c_v = @c_t, CONCAT('View = ', @c_v, ', ORDER_TICKET = ', @c_t));

SET @line_bad := (SELECT COUNT(*) FROM v_order_summary vs
                   WHERE vs.LineCount <> (SELECT COUNT(*) FROM ORDER_LINE l
                                           WHERE l.OrderID = vs.OrderID));
CALL sp_test_assert('07', 'V2 đếm đúng số dòng món của mỗi đơn', @line_bad = 0,
    CONCAT('Số đơn lệch = ', @line_bad));

SET @null_name := (SELECT COUNT(*) FROM v_order_summary WHERE CustomerName IS NULL);
CALL sp_test_assert('07', 'V2 thay khách trống bằng "Khách lẻ"', @null_name = 0,
    CONCAT('Số dòng NULL = ', @null_name));

-- ---------------------------------------------------------------------
-- 4. V3 — v_invoice_full: đủ hóa đơn, có tên thu ngân
-- ---------------------------------------------------------------------
SET @c_v := (SELECT COUNT(*) FROM v_invoice_full);
SET @c_t := (SELECT COUNT(*) FROM INVOICE);
CALL sp_test_assert('07', 'V3 v_invoice_full trả đủ số hóa đơn',
    @c_v = @c_t, CONCAT('View = ', @c_v, ', INVOICE = ', @c_t));

SET @no_cashier := (SELECT COUNT(*) FROM v_invoice_full WHERE CashierName IS NULL);
CALL sp_test_assert('07', 'V3 mọi hóa đơn có tên thu ngân', @no_cashier = 0,
    CONCAT('Số dòng thiếu = ', @no_cashier));

SET @amount_bad := (SELECT COUNT(*) FROM v_invoice_full
                     WHERE ABS(FinalAmount - (SubTotal - DiscountAmount + TaxAmount)) > 0.01);
CALL sp_test_assert('07', 'V3 số tiền trên view vẫn cân', @amount_bad = 0,
    CONCAT('Số dòng lệch = ', @amount_bad));

-- ---------------------------------------------------------------------
-- 5. V4 — v_menu_with_tags: đủ món, lãi gộp dương, tag gộp đúng
-- ---------------------------------------------------------------------
SET @c_v := (SELECT COUNT(*) FROM v_menu_with_tags);
SET @c_t := (SELECT COUNT(*) FROM MENU_ITEM);
CALL sp_test_assert('07', 'V4 v_menu_with_tags trả đủ số món',
    @c_v = @c_t, CONCAT('View = ', @c_v, ', MENU_ITEM = ', @c_t));

SET @margin_bad := (SELECT COUNT(*) FROM v_menu_with_tags
                     WHERE ABS(ProfitMargin - (Price - Cost)) > 0.01
                        OR ProfitPercent < 0);
CALL sp_test_assert('07', 'V4 ProfitMargin = Price - Cost, ProfitPercent >= 0',
    @margin_bad = 0, CONCAT('Số dòng lệch = ', @margin_bad));

SET @tag_ok := (SELECT COUNT(*) FROM v_menu_with_tags
                 WHERE Tags LIKE '%,%' AND Tags NOT LIKE '%, %');
CALL sp_test_assert('07', 'V4 gộp nhiều tag bằng dấu phẩy + khoảng trắng',
    @tag_ok = 0, CONCAT('Số dòng sai định dạng = ', @tag_ok));

-- ---------------------------------------------------------------------
-- 6. V5 — v_monthly_revenue_summary: khớp số liệu hóa đơn Paid
-- ---------------------------------------------------------------------
SET @rev_view := (SELECT COALESCE(SUM(TotalRevenue), 0) FROM v_monthly_revenue_summary);
SET @rev_inv := (SELECT COALESCE(SUM(FinalAmount), 0) FROM INVOICE WHERE PaymentStatus = 'Paid');
CALL sp_test_assert('07', 'V5 tổng doanh thu view = tổng hóa đơn Paid',
    ABS(@rev_view - @rev_inv) < 0.01,
    CONCAT('View = ', @rev_view, ', INVOICE = ', @rev_inv));

SET @cnt_view := (SELECT COALESCE(SUM(InvoiceCount), 0) FROM v_monthly_revenue_summary);
SET @cnt_inv := (SELECT COUNT(*) FROM INVOICE WHERE PaymentStatus = 'Paid');
CALL sp_test_assert('07', 'V5 tổng số hóa đơn view = số hóa đơn Paid',
    @cnt_view = @cnt_inv, CONCAT('View = ', @cnt_view, ', INVOICE = ', @cnt_inv));

SET @year_bad := (SELECT COUNT(*) FROM v_monthly_revenue_summary WHERE Year IS NULL OR Month IS NULL);
CALL sp_test_assert('07', 'V5 mọi dòng có Năm/Tháng hợp lệ', @year_bad = 0,
    CONCAT('Số dòng thiếu = ', @year_bad));

-- ---------------------------------------------------------------------
-- 7. V6 — v_low_stock_alert: đúng tập nguyên liệu dưới 1.5 lần mức tối thiểu
-- ---------------------------------------------------------------------
SET @c_v := (SELECT COUNT(*) FROM v_low_stock_alert);
SET @c_t := (SELECT COUNT(*) FROM INGREDIENT WHERE StockQuantity < MinStockLevel * 1.5);
CALL sp_test_assert('07', 'V6 v_low_stock_alert lọc đúng ngưỡng 1.5 lần',
    @c_v = @c_t, CONCAT('View = ', @c_v, ', SELECT = ', @c_t));

SET @status_bad := (SELECT COUNT(*) FROM v_low_stock_alert
                     WHERE StockStatus NOT IN ('CRITICAL','WARNING','OK'));
CALL sp_test_assert('07', 'V6 chỉ dùng 3 mức CRITICAL/WARNING/OK', @status_bad = 0,
    CONCAT('Số dòng sai = ', @status_bad));

SET @crit_bad := (SELECT COUNT(*) FROM v_low_stock_alert
                   WHERE StockStatus = 'CRITICAL' AND StockQuantity >= MinStockLevel);
CALL sp_test_assert('07', 'V6 mức CRITICAL đúng khi tồn < mức tối thiểu', @crit_bad = 0,
    CONCAT('Số dòng sai = ', @crit_bad));

-- ---------------------------------------------------------------------
-- 8. V7 — v_top_selling_items: khớp số liệu đơn Paid/Served
-- ---------------------------------------------------------------------
SET @q_v := (SELECT COALESCE(SUM(TotalQuantitySold), 0) FROM v_top_selling_items);
SET @q_t := (SELECT COALESCE(SUM(ol.Quantity), 0)
               FROM ORDER_LINE ol
               JOIN ORDER_TICKET o ON o.OrderID = ol.OrderID
              WHERE o.Status IN ('Paid','Served'));
CALL sp_test_assert('07', 'V7 tổng số lượng bán khớp đơn Paid/Served',
    @q_v = @q_t, CONCAT('View = ', @q_v, ', SELECT = ', @q_t));

SET @top_bad := (SELECT COUNT(*) FROM v_top_selling_items WHERE TotalQuantitySold < 1);
CALL sp_test_assert('07', 'V7 chỉ chứa món bán >= 1 (HAVING đúng)', @top_bad = 0,
    CONCAT('Số dòng sai = ', @top_bad));

-- ---------------------------------------------------------------------
-- 9. V8 — v_employee_shift_summary: đủ nhân viên, tổng giờ khớp
-- ---------------------------------------------------------------------
SET @c_v := (SELECT COUNT(*) FROM v_employee_shift_summary);
SET @c_t := (SELECT COUNT(*) FROM EMPLOYEE);
CALL sp_test_assert('07', 'V8 v_employee_shift_summary trả đủ nhân viên',
    @c_v = @c_t, CONCAT('View = ', @c_v, ', EMPLOYEE = ', @c_t));

SET @hours_v := (SELECT COALESCE(SUM(TotalHours), 0) FROM v_employee_shift_summary);
SET @hours_t := (SELECT COALESCE(SUM(HoursWorked), 0) FROM WORK_SHIFT);
CALL sp_test_assert('07', 'V8 tổng giờ làm khớp WORK_SHIFT',
    ABS(@hours_v - @hours_t) < 0.01,
    CONCAT('View = ', @hours_v, ', WORK_SHIFT = ', @hours_t));

-- ---------------------------------------------------------------------
-- KẾT QUẢ FILE 07
-- ---------------------------------------------------------------------
SELECT TestID, TestName, Status, Detail
  FROM _test_log WHERE FileName = '07' ORDER BY TestID;

SELECT CONCAT('test_07_views: ',
              SUM(Status = 'PASS'), ' PASS / ',
              SUM(Status = 'FAIL'), ' FAIL / ',
              SUM(Status = 'SKIP'), ' SKIP') AS KetQua
  FROM _test_log WHERE FileName = '07';
