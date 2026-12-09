-- =====================================================================
-- 08_queries.sql
-- BÀI TẬP LỚN 2 - HỆ CƠ SỞ DỮ LIỆU (CO2013) - HK261
-- NHÓM 03: Tuấn (2353272) – Trưởng nhóm, Hiếu (2352325)
-- GV: ThS. Nguyễn Minh Tâm
--
-- BỔ TRỢ: CÁC TRUY VẤN MẪU ĐỂ DEMO (file hỗ trợ, không bắt buộc bởi đề bài)
-- Tập hợp các câu truy vấn SELECT tiêu biểu minh hoạ cho ứng dụng:
--   1. Truy vấn đơn giản (SELECT + WHERE + ORDER BY)
--   2. Truy vấn nâng cao (JOIN nhiều bảng, GROUP BY, HAVING)
--   3. Truy vấn con (subquery, EXISTS, ANY/ALL)
--   4. Truy vấn với hàm tổng hợp và CASE
-- =====================================================================

-- Bắt buộc: script chứa tiếng Việt — đọc/ghi bằng utf8mb4 để không bị lỗi chữ
SET NAMES utf8mb4;

USE restaurant_cafe_db;

-- =====================================================================
-- 1. TRUY VẤN ĐƠN GIẢN (SELECT)
-- =====================================================================

-- 1.1. Danh sách toàn bộ nhân viên đang Active
SELECT EmployeeID, EmployeeCode, FullName, Gender, Salary, HireDate, Status
FROM EMPLOYEE
WHERE Status = 'Active'
ORDER BY HireDate DESC;

-- 1.2. Danh sách món ăn kèm danh mục, sắp xếp theo giá giảm dần
SELECT
    mi.ItemCode,
    mi.ItemName,
    c.CategoryName,
    mi.Price,
    mi.Status
FROM MENU_ITEM mi
JOIN CATEGORY c ON c.CategoryID = mi.CategoryID
ORDER BY mi.Price DESC;

-- 1.3. Tìm bàn trống theo khu vực
SELECT
    t.TableNumber,
    z.ZoneName,
    t.Capacity,
    t.Status
FROM DINING_TABLE t
JOIN ZONE z ON z.ZoneID = t.ZoneID
WHERE t.Status = 'Available' AND z.Status = 'Open'
ORDER BY z.ZoneName, t.TableNumber;

-- =====================================================================
-- 2. TRUY VẤN NÂNG CAO (JOIN, GROUP BY, HAVING)
-- =====================================================================

-- 2.1. Doanh thu theo khu vực (JOIN 4 bảng + GROUP BY)
SELECT
    z.ZoneID,
    z.ZoneName,
    COUNT(DISTINCT o.OrderID) AS OrderCount,
    SUM(o.TotalAmount)        AS TotalRevenue,
    AVG(o.TotalAmount)        AS AvgOrderValue
FROM ZONE z
JOIN DINING_TABLE t ON t.ZoneID = z.ZoneID
JOIN ORDER_TICKET o ON o.TableID = t.TableID
WHERE o.Status IN ('Paid','Served')
GROUP BY z.ZoneID, z.ZoneName
HAVING SUM(o.TotalAmount) > 0
ORDER BY TotalRevenue DESC;

-- 2.2. Món bán chạy nhất (JOIN 4 bảng + GROUP BY + HAVING + ORDER BY)
SELECT
    mi.ItemCode,
    mi.ItemName,
    c.CategoryName,
    COUNT(ol.OrderID) AS TimesOrdered,
    SUM(ol.Quantity)  AS TotalQuantity,
    SUM(ol.SubTotal)  AS TotalRevenue
FROM MENU_ITEM mi
JOIN CATEGORY c     ON c.CategoryID = mi.CategoryID
JOIN ORDER_LINE ol  ON ol.ItemID = mi.ItemID
JOIN ORDER_TICKET o ON o.OrderID = ol.OrderID
WHERE o.Status = 'Paid'
GROUP BY mi.ItemID, mi.ItemCode, mi.ItemName, c.CategoryName
HAVING SUM(ol.Quantity) >= 2
ORDER BY TotalQuantity DESC, TotalRevenue DESC
LIMIT 10;

-- 2.3. Top 5 khách hàng thân thiết nhất (theo tổng chi tiêu)
SELECT
    c.CustomerID,
    c.CustomerName,
    c.Phone,
    c.LoyaltyPoints,
    COUNT(o.OrderID) AS OrderCount,
    SUM(o.TotalAmount) AS TotalSpent
FROM CUSTOMER c
JOIN ORDER_TICKET o ON o.CustomerID = c.CustomerID
WHERE o.Status = 'Paid'
GROUP BY c.CustomerID, c.CustomerName, c.Phone, c.LoyaltyPoints
ORDER BY TotalSpent DESC
LIMIT 5;

-- 2.4. Số ca làm việc của từng nhân viên trong tháng hiện tại
SELECT
    e.EmployeeCode,
    e.FullName,
    COUNT(ws.ShiftID)         AS ShiftCount,
    SUM(ws.HoursWorked)       AS TotalHours,
    AVG(ws.HoursWorked)       AS AvgHoursPerShift
FROM EMPLOYEE e
LEFT JOIN WORK_SHIFT ws ON ws.EmployeeID = e.EmployeeID
    AND MONTH(ws.ShiftDate) = MONTH(CURRENT_DATE)
    AND YEAR(ws.ShiftDate)  = YEAR(CURRENT_DATE)
GROUP BY e.EmployeeID, e.EmployeeCode, e.FullName
ORDER BY TotalHours DESC NULLS LAST;

-- =====================================================================
-- 3. TRUY VẤN SỬ DỤNG VIEW
-- =====================================================================

-- 3.1. Xem tóm tắt đơn hàng qua view
SELECT * FROM v_order_summary
ORDER BY OrderDate DESC
LIMIT 10;

-- 3.2. Xem hóa đơn đầy đủ qua view
SELECT * FROM v_invoice_full
ORDER BY InvoiceDate DESC
LIMIT 10;

-- 3.3. Cảnh báo nguyên liệu sắp hết qua view
SELECT * FROM v_low_stock_alert
ORDER BY StockStatus, Shortage DESC;

-- 3.4. Top món bán chạy qua view
SELECT * FROM v_top_selling_items
ORDER BY TotalQuantitySold DESC
LIMIT 10;

-- 3.5. Doanh thu theo tháng qua view
SELECT * FROM v_monthly_revenue_summary;

-- =====================================================================
-- 4. TRUY VẤN SỬ DỤNG HÀM (FUNCTION)
-- =====================================================================

-- 4.1. Tính tổng tiền 1 đơn (dùng function)
SELECT
    o.OrderID,
    o.OrderDate,
    o.TotalAmount AS StoredTotal,
    fn_calculate_order_total(o.OrderID) AS CalculatedTotal,
    fn_calculate_order_total(o.OrderID) - o.TotalAmount AS Diff
FROM ORDER_TICKET o
WHERE o.Status IN ('Paid','Served')
ORDER BY o.OrderID;

-- 4.2. Số ca làm việc của nhân viên tháng 11 (dùng function)
SELECT
    e.EmployeeCode,
    e.FullName,
    fn_get_employee_shift_count(e.EmployeeID, 11) AS ShiftsInNovember
FROM EMPLOYEE e
WHERE e.Status = 'Active';

-- 4.3. Lương thực tế của waiter tháng 11
SELECT
    e.EmployeeCode,
    e.FullName,
    e.Salary AS BaseSalary,
    fn_get_employee_payroll(e.EmployeeID, 11) AS TotalPayroll
FROM EMPLOYEE e
JOIN WAITER w ON w.EmployeeID = e.EmployeeID
WHERE e.Status = 'Active';

-- 4.4. Kiểm tra nguyên liệu sắp hết (dùng function)
SELECT
    ing.IngredientID,
    ing.IngredientName,
    ing.StockQuantity,
    ing.MinStockLevel,
    fn_check_low_stock(ing.IngredientID) AS IsLowStock
FROM INGREDIENT ing
ORDER BY fn_check_low_stock(ing.IngredientID) DESC, ing.StockQuantity ASC;

-- =====================================================================
-- 5. TRUY VẤN SỬ DỤNG THỦ TỤC (PROCEDURE)
-- =====================================================================

-- 5.1. Tính doanh thu tháng 11/2026
CALL sp_calculate_monthly_revenue(11, 2026, @total, @count, @avg);
SELECT
    @total  AS MonthlyRevenue,
    @count  AS InvoiceCount,
    @avg    AS AvgInvoiceValue;

-- 5.2. Lấy top 10 món bán chạy
CALL sp_get_top_selling_items(10);

-- 5.3. Liệt kê nguyên liệu sắp hết
CALL sp_get_low_stock_ingredients();

-- 5.4. Áp dụng khuyến mãi SUMMER26 cho đơn số 6
CALL sp_apply_promotion_to_order(6, 1, @discount, @status);
SELECT @discount AS DiscountApplied, @status AS Status;

-- 5.5. Hủy đơn số 14 với lý do test
CALL sp_cancel_order(14, 'Test hủy đơn từ admin', @cancel_status);
SELECT @cancel_status AS CancelStatus;

-- =====================================================================
-- 6. TRUY VẤN PHỨC TẠP (SUBQUERY, EXISTS, IN)
-- =====================================================================

-- 6.1. Khách hàng chưa từng đặt hàng (dùng NOT EXISTS)
SELECT c.*
FROM CUSTOMER c
WHERE NOT EXISTS (
    SELECT 1 FROM ORDER_TICKET o WHERE o.CustomerID = c.CustomerID
);

-- 6.2. Món ăn chưa từng được bán (NOT IN)
SELECT mi.ItemCode, mi.ItemName, mi.Price
FROM MENU_ITEM mi
WHERE mi.ItemID NOT IN (
    SELECT ol.ItemID FROM ORDER_LINE ol
);

-- 6.3. Nhân viên có lương cao hơn mức lương trung bình (subquery)
SELECT EmployeeCode, FullName, Salary
FROM EMPLOYEE
WHERE Salary > (SELECT AVG(Salary) FROM EMPLOYEE)
ORDER BY Salary DESC;

-- 6.4. Đơn hàng có tổng tiền > trung bình tất cả đơn (subquery)
SELECT OrderID, OrderDate, TotalAmount
FROM ORDER_TICKET
WHERE TotalAmount > (
    SELECT AVG(TotalAmount) FROM ORDER_TICKET WHERE Status = 'Paid'
)
ORDER BY TotalAmount DESC;

-- 6.5. Thống kê doanh thu theo từng ngày trong tháng
SELECT
    DATE(o.OrderDate) AS OrderDay,
    COUNT(*) AS OrderCount,
    SUM(o.TotalAmount) AS DailyRevenue,
    AVG(o.TotalAmount) AS AvgOrderValue
FROM ORDER_TICKET o
WHERE o.Status = 'Paid'
  AND MONTH(o.OrderDate) = MONTH(CURRENT_DATE)
  AND YEAR(o.OrderDate) = YEAR(CURRENT_DATE)
GROUP BY DATE(o.OrderDate)
ORDER BY OrderDay;

-- =====================================================================
-- 7. TRUY VẤN BÁO CÁO TỔNG HỢP
-- =====================================================================

-- 7.1. Báo cáo tổng quan
SELECT
    (SELECT COUNT(*) FROM EMPLOYEE)        AS TotalEmployees,
    (SELECT COUNT(*) FROM MENU_ITEM)       AS TotalMenuItems,
    (SELECT COUNT(*) FROM DINING_TABLE)    AS TotalTables,
    (SELECT COUNT(*) FROM CUSTOMER)        AS TotalCustomers,
    (SELECT COUNT(*) FROM ORDER_TICKET)    AS TotalOrders,
    (SELECT COUNT(*) FROM INVOICE)         AS TotalInvoices,
    (SELECT COUNT(*) FROM SUPPLIER)        AS TotalSuppliers,
    (SELECT COUNT(*) FROM INGREDIENT)      AS TotalIngredients,
    (SELECT COALESCE(SUM(FinalAmount), 0) FROM INVOICE WHERE PaymentStatus='Paid')
                                            AS TotalRevenuePaid;

-- 7.2. Báo cáo doanh thu theo phương thức thanh toán
SELECT
    PaymentMethod,
    COUNT(*) AS InvoiceCount,
    SUM(FinalAmount) AS TotalRevenue,
    AVG(FinalAmount) AS AvgValue
FROM INVOICE
WHERE PaymentStatus = 'Paid'
GROUP BY PaymentMethod
ORDER BY TotalRevenue DESC;

-- 7.3. Báo cáo hiệu suất nhân viên waiter
SELECT
    e.EmployeeCode,
    e.FullName,
    COUNT(DISTINCT o.OrderID) AS OrdersServed,
    SUM(o.TotalAmount) AS RevenueGenerated,
    COUNT(DISTINCT ws.ShiftID) AS ShiftsWorked,
    SUM(ws.HoursWorked) AS TotalHours
FROM EMPLOYEE e
JOIN WAITER w ON w.EmployeeID = e.EmployeeID
LEFT JOIN ORDER_TICKET o ON o.WaiterID = e.EmployeeID AND o.Status = 'Paid'
LEFT JOIN WORK_SHIFT ws ON ws.EmployeeID = e.EmployeeID
GROUP BY e.EmployeeID, e.EmployeeCode, e.FullName
ORDER BY RevenueGenerated DESC;
