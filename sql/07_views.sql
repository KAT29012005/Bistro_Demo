-- =====================================================================
-- 07_views.sql
-- BÀI TẬP LỚN 2 - HỆ CƠ SỞ DỮ LIỆU (CO2013) - HK261
-- NHÓM 03: Tuấn (2353272) – Trưởng nhóm, Hiếu (2352325)
-- GV: ThS. Nguyễn Minh Tâm
--
-- BỔ TRỢ: VIEW CHO CÁC TRUY VẤN PHỨC TẠP (file hỗ trợ, không bắt buộc bởi đề bài)
-- Views: 8 view cho các truy vấn thường dùng trong ứng dụng và báo cáo:
--   V1. v_employee_with_role       — nhân viên + vai trò + sếp (JOIN 5 bảng)
--   V2. v_order_summary            — tổng quan đơn hàng (JOIN 4 bảng)
--   V3. v_invoice_full             — hóa đơn đầy đủ (JOIN 3 bảng)
--   V4. v_menu_with_tags           — món ăn + tags (GROUP_CONCAT)
--   V5. v_monthly_revenue_summary  — doanh thu theo tháng (GROUP BY + HAVING)
--   V6. v_low_stock_alert          — cảnh báo tồn kho thấp (CASE + LEFT JOIN)
--   V7. v_top_selling_items        — top món bán chạy (GROUP BY + ORDER BY)
--   V8. v_employee_shift_summary   — tổng hợp ca làm (GROUP BY + SUM)
-- =====================================================================

-- Bắt buộc: script chứa tiếng Việt — đọc/ghi bằng utf8mb4 để không bị lỗi chữ
SET NAMES utf8mb4;

USE restaurant_cafe_db;

-- =====================================================================
-- V1. v_employee_with_role - Hiển thị nhân viên + role + sếp
-- JOIN EMPLOYEE (self) + MANAGER + CASHIER + WAITER + USER_ACCOUNT
-- =====================================================================
DROP VIEW IF EXISTS v_employee_with_role;
CREATE VIEW v_employee_with_role AS
SELECT
    e.EmployeeID,
    e.EmployeeCode,
    e.FullName,
    e.Gender,
    e.Salary,
    e.HireDate,
    e.Status,
    CASE
        WHEN m.EmployeeID IS NOT NULL THEN CONCAT('Manager (', m.Department, ')')
        WHEN c.EmployeeID IS NOT NULL THEN CONCAT('Cashier (', c.Shift, ')')
        WHEN w.EmployeeID IS NOT NULL THEN CONCAT('Waiter (', w.ServiceArea, ')')
        ELSE 'Staff'
    END AS Role,
    sup.FullName AS SupervisorName,
    u.Username,
    u.LastLogin
FROM EMPLOYEE e
LEFT JOIN MANAGER m ON m.EmployeeID = e.EmployeeID
LEFT JOIN CASHIER c ON c.EmployeeID = e.EmployeeID
LEFT JOIN WAITER w ON w.EmployeeID = e.EmployeeID
LEFT JOIN EMPLOYEE sup ON sup.EmployeeID = e.SupervisorID
LEFT JOIN USER_ACCOUNT u ON u.EmployeeID = e.EmployeeID;

-- =====================================================================
-- V2. v_order_summary - Tóm tắt đơn hàng + khách + bàn + waiter
-- JOIN 5 bảng: ORDER_TICKET + CUSTOMER + DINING_TABLE + WAITER + EMPLOYEE
-- =====================================================================
DROP VIEW IF EXISTS v_order_summary;
CREATE VIEW v_order_summary AS
SELECT
    o.OrderID,
    o.OrderDate,
    o.Status,
    o.TotalAmount,
    COALESCE(c.CustomerName, 'Khách lẻ') AS CustomerName,
    c.Phone AS CustomerPhone,
    COALESCE(t.TableNumber, 'Take-away') AS TableNumber,
    z.ZoneName,
    e.FullName AS WaiterName,
    (SELECT COUNT(*) FROM ORDER_LINE ol WHERE ol.OrderID = o.OrderID) AS LineCount
FROM ORDER_TICKET o
LEFT JOIN CUSTOMER c ON c.CustomerID = o.CustomerID
LEFT JOIN DINING_TABLE t ON t.TableID = o.TableID
LEFT JOIN ZONE z ON z.ZoneID = t.ZoneID
LEFT JOIN WAITER w ON w.EmployeeID = o.WaiterID
LEFT JOIN EMPLOYEE e ON e.EmployeeID = w.EmployeeID;

-- =====================================================================
-- V3. v_invoice_full - Hóa đơn đầy đủ thông tin
-- =====================================================================
DROP VIEW IF EXISTS v_invoice_full;
CREATE VIEW v_invoice_full AS
SELECT
    i.InvoiceID,
    i.InvoiceNumber,
    i.InvoiceDate,
    i.OrderID,
    o.OrderDate,
    COALESCE(c.CustomerName, 'Khách lẻ') AS CustomerName,
    t.TableNumber,
    i.SubTotal,
    i.DiscountAmount,
    i.TaxAmount,
    i.FinalAmount,
    i.PaymentMethod,
    i.PaymentStatus,
    e.FullName AS CashierName
FROM INVOICE i
JOIN ORDER_TICKET o ON o.OrderID = i.OrderID
LEFT JOIN CUSTOMER c ON c.CustomerID = o.CustomerID
LEFT JOIN DINING_TABLE t ON t.TableID = o.TableID
JOIN CASHIER cs ON cs.EmployeeID = i.CashierID
JOIN EMPLOYEE e ON e.EmployeeID = cs.EmployeeID;

-- =====================================================================
-- V4. v_menu_with_tags - Món ăn + danh mục + tags
-- =====================================================================
DROP VIEW IF EXISTS v_menu_with_tags;
CREATE VIEW v_menu_with_tags AS
SELECT
    mi.ItemID,
    mi.ItemCode,
    mi.ItemName,
    c.CategoryName,
    parent.CategoryName AS ParentCategory,
    mi.Price,
    mi.Cost,
    (mi.Price - mi.Cost) AS ProfitMargin,
    ROUND((mi.Price - mi.Cost) / mi.Price * 100, 2) AS ProfitPercent,
    mi.Status,
    GROUP_CONCAT(mit.TagName ORDER BY mit.TagName SEPARATOR ', ') AS Tags
FROM MENU_ITEM mi
JOIN CATEGORY c ON c.CategoryID = mi.CategoryID
LEFT JOIN CATEGORY parent ON parent.CategoryID = c.ParentCategoryID
LEFT JOIN MENU_ITEM_TAG mit ON mit.ItemID = mi.ItemID
GROUP BY mi.ItemID, mi.ItemCode, mi.ItemName, c.CategoryName,
         parent.CategoryName, mi.Price, mi.Cost, mi.Status;

-- =====================================================================
-- V5. v_monthly_revenue_summary - Doanh thu theo tháng
-- Sử dụng GROUP BY + hàm tổng hợp
-- =====================================================================
DROP VIEW IF EXISTS v_monthly_revenue_summary;
CREATE VIEW v_monthly_revenue_summary AS
SELECT
    YEAR(InvoiceDate) AS Year,
    MONTH(InvoiceDate) AS Month,
    COUNT(*) AS InvoiceCount,
    SUM(SubTotal) AS TotalSubTotal,
    SUM(DiscountAmount) AS TotalDiscount,
    SUM(TaxAmount) AS TotalTax,
    SUM(FinalAmount) AS TotalRevenue,
    AVG(FinalAmount) AS AvgInvoiceValue,
    MAX(FinalAmount) AS MaxInvoiceValue,
    MIN(FinalAmount) AS MinInvoiceValue
FROM INVOICE
WHERE PaymentStatus = 'Paid'
GROUP BY YEAR(InvoiceDate), MONTH(InvoiceDate)
ORDER BY Year DESC, Month DESC;

-- =====================================================================
-- V6. v_low_stock_alert - Cảnh báo nguyên liệu sắp hết
-- =====================================================================
DROP VIEW IF EXISTS v_low_stock_alert;
CREATE VIEW v_low_stock_alert AS
SELECT
    ing.IngredientID,
    ing.IngredientName,
    ing.Unit,
    ing.StockQuantity,
    ing.MinStockLevel,
    CASE
        WHEN ing.StockQuantity < ing.MinStockLevel THEN 'CRITICAL'
        WHEN ing.StockQuantity < ing.MinStockLevel * 1.5 THEN 'WARNING'
        ELSE 'OK'
    END AS StockStatus,
    ROUND((ing.MinStockLevel - ing.StockQuantity), 2) AS Shortage,
    sup.SupplierName,
    sup.Phone AS SupplierPhone,
    sup.Email AS SupplierEmail
FROM INGREDIENT ing
LEFT JOIN SUPPLIER sup ON sup.SupplierID = ing.SupplierID
WHERE ing.StockQuantity < ing.MinStockLevel * 1.5;

-- =====================================================================
-- V7. v_top_selling_items - Món bán chạy nhất
-- =====================================================================
DROP VIEW IF EXISTS v_top_selling_items;
CREATE VIEW v_top_selling_items AS
SELECT
    mi.ItemID,
    mi.ItemCode,
    mi.ItemName,
    c.CategoryName,
    mi.Price,
    COUNT(ol.OrderID) AS TimesOrdered,
    SUM(ol.Quantity) AS TotalQuantitySold,
    SUM(ol.SubTotal) AS TotalRevenue,
    ROUND(SUM(ol.SubTotal) / NULLIF(SUM(ol.Quantity), 0), 2) AS AvgPricePerUnit
FROM MENU_ITEM mi
JOIN CATEGORY c ON c.CategoryID = mi.CategoryID
JOIN ORDER_LINE ol ON ol.ItemID = mi.ItemID
JOIN ORDER_TICKET ot ON ot.OrderID = ol.OrderID
WHERE ot.Status IN ('Paid', 'Served')
GROUP BY mi.ItemID, mi.ItemCode, mi.ItemName, c.CategoryName, mi.Price
HAVING SUM(ol.Quantity) >= 1;

-- =====================================================================
-- V8. v_employee_shift_summary - Ca làm việc theo nhân viên
-- =====================================================================
DROP VIEW IF EXISTS v_employee_shift_summary;
CREATE VIEW v_employee_shift_summary AS
SELECT
    e.EmployeeID,
    e.EmployeeCode,
    e.FullName,
    CASE
        WHEN m.EmployeeID IS NOT NULL THEN 'Manager'
        WHEN c.EmployeeID IS NOT NULL THEN 'Cashier'
        WHEN w.EmployeeID IS NOT NULL THEN 'Waiter'
        ELSE 'Staff'
    END AS Role,
    COUNT(ws.ShiftID) AS TotalShifts,
    SUM(ws.HoursWorked) AS TotalHours,
    AVG(ws.HoursWorked) AS AvgHoursPerShift,
    MAX(ws.ShiftDate) AS LastShiftDate
FROM EMPLOYEE e
LEFT JOIN MANAGER m ON m.EmployeeID = e.EmployeeID
LEFT JOIN CASHIER c ON c.EmployeeID = e.EmployeeID
LEFT JOIN WAITER w ON w.EmployeeID = e.EmployeeID
LEFT JOIN WORK_SHIFT ws ON ws.EmployeeID = e.EmployeeID
GROUP BY e.EmployeeID, e.EmployeeCode, e.FullName,
         m.EmployeeID, c.EmployeeID, w.EmployeeID;

-- =====================================================================
-- Kiểm tra views đã tạo
-- =====================================================================
SELECT
    TABLE_NAME AS ViewName,
    CREATE_TIME
FROM information_schema.TABLES
WHERE TABLE_SCHEMA = 'restaurant_cafe_db'
  AND TABLE_TYPE = 'VIEW'
ORDER BY TABLE_NAME;
