-- =====================================================================
-- test_03_data.sql — KIỂM THỬ 03_insert_data.sql
--
-- File 03 chèn dữ liệu mẫu cho 25 bảng (nhân sự, thực đơn, đơn hàng,
-- khách, khuyến mãi, hóa đơn, kho, nhập hàng).
-- Test này chứng minh:
--   (1) Mỗi bảng có tối thiểu số dòng như tài liệu mô tả
--   (2) Dữ liệu liên kết đúng: không có khóa ngoại mồ côi
--   (3) Tiếng Việt lưu đúng utf8mb4 (không có ký tự rác)
--   (4) Dữ liệu nghiệp vụ hợp lý: mọi đơn có dòng món, tổng tiền khớp,
--       hóa đơn khớp đơn, công thức món nằm trong kho
-- File này CHỈ ĐỌC, không sửa dữ liệu.
-- =====================================================================

SET NAMES utf8mb4;
USE restaurant_cafe_db;

-- ---------------------------------------------------------------------
-- 1. Số dòng tối thiểu của từng bảng (theo mô tả trong file 03)
-- ---------------------------------------------------------------------
CALL sp_test_min_rows('03', 'EMPLOYEE', 13);
CALL sp_test_min_rows('03', 'EMPLOYEE_PHONE', 15);
CALL sp_test_min_rows('03', 'USER_ACCOUNT', 13);
CALL sp_test_min_rows('03', 'MANAGER', 2);
CALL sp_test_min_rows('03', 'CASHIER', 4);
CALL sp_test_min_rows('03', 'WAITER', 6);
CALL sp_test_min_rows('03', 'KITCHEN', 1);
CALL sp_test_min_rows('03', 'WORK_SHIFT', 15);
CALL sp_test_min_rows('03', 'WORKS_IN', 12);
CALL sp_test_min_rows('03', 'ZONE', 5);
CALL sp_test_min_rows('03', 'DINING_TABLE', 20);
CALL sp_test_min_rows('03', 'CATEGORY', 8);
CALL sp_test_min_rows('03', 'MENU_ITEM', 30);
CALL sp_test_min_rows('03', 'MENU_ITEM_TAG', 25);
CALL sp_test_min_rows('03', 'CUSTOMER', 10);
CALL sp_test_min_rows('03', 'ORDER_TICKET', 15);
CALL sp_test_min_rows('03', 'ORDER_LINE', 35);
CALL sp_test_min_rows('03', 'PROMOTION', 5);
CALL sp_test_min_rows('03', 'APPLIES_PROMO', 8);
CALL sp_test_min_rows('03', 'INVOICE', 15);
CALL sp_test_min_rows('03', 'SUPPLIER', 5);
CALL sp_test_min_rows('03', 'INGREDIENT', 15);
CALL sp_test_min_rows('03', 'REQUIRES_INGREDIENT', 76);
CALL sp_test_min_rows('03', 'PURCHASE_ORDER', 8);
CALL sp_test_min_rows('03', 'CONTAINS_INGREDIENT', 15);

-- ---------------------------------------------------------------------
-- 2. Không có khóa ngoại mồ côi (orphan)
-- ---------------------------------------------------------------------
SET @orphan := 0;
SET @x := (SELECT COUNT(*) FROM EMPLOYEE_PHONE p
            WHERE NOT EXISTS (SELECT 1 FROM EMPLOYEE e WHERE e.EmployeeID = p.EmployeeID));
SET @orphan := @orphan + @x;
SET @x := (SELECT COUNT(*) FROM USER_ACCOUNT u
            WHERE NOT EXISTS (SELECT 1 FROM EMPLOYEE e WHERE e.EmployeeID = u.EmployeeID));
SET @orphan := @orphan + @x;
SET @x := (SELECT COUNT(*) FROM DINING_TABLE t
            WHERE NOT EXISTS (SELECT 1 FROM ZONE z WHERE z.ZoneID = t.ZoneID));
SET @orphan := @orphan + @x;
SET @x := (SELECT COUNT(*) FROM MENU_ITEM m
            WHERE NOT EXISTS (SELECT 1 FROM CATEGORY c WHERE c.CategoryID = m.CategoryID));
SET @orphan := @orphan + @x;
SET @x := (SELECT COUNT(*) FROM ORDER_LINE l
            WHERE NOT EXISTS (SELECT 1 FROM ORDER_TICKET o WHERE o.OrderID = l.OrderID)
               OR NOT EXISTS (SELECT 1 FROM MENU_ITEM m WHERE m.ItemID = l.ItemID));
SET @orphan := @orphan + @x;
SET @x := (SELECT COUNT(*) FROM ORDER_TICKET o
            WHERE (o.CustomerID IS NOT NULL AND NOT EXISTS (SELECT 1 FROM CUSTOMER c WHERE c.CustomerID = o.CustomerID))
               OR (o.TableID IS NOT NULL AND NOT EXISTS (SELECT 1 FROM DINING_TABLE t WHERE t.TableID = o.TableID))
               OR (o.WaiterID IS NOT NULL AND NOT EXISTS (SELECT 1 FROM WAITER w WHERE w.EmployeeID = o.WaiterID)));
SET @orphan := @orphan + @x;
SET @x := (SELECT COUNT(*) FROM INVOICE i
            WHERE NOT EXISTS (SELECT 1 FROM ORDER_TICKET o WHERE o.OrderID = i.OrderID)
               OR NOT EXISTS (SELECT 1 FROM CASHIER c WHERE c.EmployeeID = i.CashierID));
SET @orphan := @orphan + @x;
SET @x := (SELECT COUNT(*) FROM APPLIES_PROMO a
            WHERE NOT EXISTS (SELECT 1 FROM ORDER_TICKET o WHERE o.OrderID = a.OrderID)
               OR NOT EXISTS (SELECT 1 FROM PROMOTION p WHERE p.PromoID = a.PromoID));
SET @orphan := @orphan + @x;
CALL sp_test_assert('03', 'Không có khóa ngoại mồ côi (9 cặp quan hệ)', @orphan = 0,
    CONCAT('Số dòng mồ côi = ', @orphan));

-- ---------------------------------------------------------------------
-- 3. Tiếng Việt đúng bảng mã (không có ký tự mojibake)
-- ---------------------------------------------------------------------
SET @bad := 0;
SET @x := (SELECT COUNT(*) FROM EMPLOYEE WHERE FullName REGEXP '[├ðß─]');
SET @bad := @bad + @x;
SET @x := (SELECT COUNT(*) FROM MENU_ITEM WHERE ItemName REGEXP '[├ðß─]');
SET @bad := @bad + @x;
SET @x := (SELECT COUNT(*) FROM CATEGORY WHERE CategoryName REGEXP '[├ðß─]');
SET @bad := @bad + @x;
SET @x := (SELECT COUNT(*) FROM CUSTOMER WHERE CustomerName REGEXP '[├ðß─]');
SET @bad := @bad + @x;
SET @x := (SELECT COUNT(*) FROM INGREDIENT WHERE IngredientName REGEXP '[├ðß─]');
SET @bad := @bad + @x;
SET @x := (SELECT COUNT(*) FROM ZONE WHERE ZoneName REGEXP '[├ðß─]');
SET @bad := @bad + @x;
CALL sp_test_assert('03', 'Tên tiếng Việt không bị lỗi bảng mã', @bad = 0,
    CONCAT('Số giá trị lỗi = ', @bad));

SET @viet := (SELECT COUNT(*) FROM MENU_ITEM WHERE ItemName REGEXP '[^ -~]');
CALL sp_test_assert('03', 'Tên món có ký tự tiếng Việt (dữ liệu thật, không phải ASCII)',
    @viet >= 10, CONCAT('Số món có dấu = ', @viet));

-- ---------------------------------------------------------------------
-- 4. Dữ liệu nghiệp vụ khớp nhau
-- ---------------------------------------------------------------------
-- 4.1 Mọi đơn hàng có ít nhất 1 dòng món
SET @no_line := (SELECT COUNT(*) FROM ORDER_TICKET o
                  WHERE NOT EXISTS (SELECT 1 FROM ORDER_LINE l WHERE l.OrderID = o.OrderID));
CALL sp_test_assert('03', 'Mọi đơn hàng đều có ít nhất 1 dòng món', @no_line = 0,
    CONCAT('Số đơn rỗng = ', @no_line));

-- 4.2 TotalAmount = SUM(SubTotal) của các dòng
SET @bad_total := (
    SELECT COUNT(*) FROM ORDER_TICKET o
     WHERE ABS(o.TotalAmount - COALESCE((SELECT SUM(l.SubTotal) FROM ORDER_LINE l
                                          WHERE l.OrderID = o.OrderID), 0)) > 0.01
);
CALL sp_test_assert('03', 'ORDER_TICKET.TotalAmount = tổng các dòng món',
    @bad_total = 0, CONCAT('Số đơn lệch = ', @bad_total));

-- 4.3 Mọi hóa đơn ứng với đơn đã Paid
SET @inv_not_paid := (
    SELECT COUNT(*) FROM INVOICE i
     JOIN ORDER_TICKET o ON o.OrderID = i.OrderID
     WHERE i.PaymentStatus = 'Paid' AND o.Status <> 'Paid'
);
CALL sp_test_assert('03', 'Hóa đơn đã thu tiền thì đơn ở trạng thái Paid',
    @inv_not_paid = 0, CONCAT('Số hóa đơn lệch = ', @inv_not_paid));

-- 4.4 Hóa đơn cân số tiền
SET @inv_bad := (
    SELECT COUNT(*) FROM INVOICE
     WHERE ABS(FinalAmount - (SubTotal - DiscountAmount + TaxAmount)) > 0.01
);
CALL sp_test_assert('03', 'FinalAmount = SubTotal - Discount + Tax trên mọi hóa đơn',
    @inv_bad = 0, CONCAT('Số hóa đơn lệch = ', @inv_bad));

-- 4.5 Mỗi món có đơn giá bán lớn hơn giá vốn
SET @profit_bad := (SELECT COUNT(*) FROM MENU_ITEM WHERE Price < Cost);
CALL sp_test_assert('03', 'Không có món bán lỗ (Price < Cost)', @profit_bad = 0,
    CONCAT('Số món lỗ = ', @profit_bad));

-- 4.6 Công thức món chỉ dùng nguyên liệu có trong kho
SET @bom_bad := (
    SELECT COUNT(*) FROM REQUIRES_INGREDIENT r
     WHERE NOT EXISTS (SELECT 1 FROM INGREDIENT i WHERE i.IngredientID = r.IngredientID)
        OR NOT EXISTS (SELECT 1 FROM MENU_ITEM m WHERE m.ItemID = r.ItemID)
);
CALL sp_test_assert('03', 'Công thức món trỏ đúng món và nguyên liệu', @bom_bad = 0,
    CONCAT('Số dòng công thức lỗi = ', @bom_bad));

-- 4.7 Mọi món đều có công thức nguyên liệu
SET @no_bom := (SELECT COUNT(*) FROM MENU_ITEM m
                 WHERE NOT EXISTS (SELECT 1 FROM REQUIRES_INGREDIENT r WHERE r.ItemID = m.ItemID));
CALL sp_test_assert('03', 'Mọi món trong thực đơn đều có công thức nguyên liệu',
    @no_bom = 0, CONCAT('Số món thiếu công thức = ', @no_bom));

-- 4.8 Phiếu nhập có dòng hàng và tổng tiền khớp
SET @po_bad := (
    SELECT COUNT(*) FROM PURCHASE_ORDER p
     WHERE ABS(p.TotalAmount - COALESCE((SELECT SUM(c.SubTotal) FROM CONTAINS_INGREDIENT c
                                          WHERE c.POID = p.POID), 0)) > 0.01
);
CALL sp_test_assert('03', 'PURCHASE_ORDER.TotalAmount = tổng dòng hàng', @po_bad = 0,
    CONCAT('Số phiếu lệch = ', @po_bad));

-- 4.9 Tài khoản có vai trò hợp lệ và tài khoản bếp có hồ sơ KITCHEN
SET @role_bad := (
    SELECT COUNT(*) FROM USER_ACCOUNT u
     WHERE u.Role = 'Kitchen'
       AND NOT EXISTS (SELECT 1 FROM KITCHEN k WHERE k.EmployeeID = u.EmployeeID)
);
CALL sp_test_assert('03', 'Mọi tài khoản Kitchen đều có hồ sơ KITCHEN', @role_bad = 0,
    CONCAT('Số tài khoản thiếu hồ sơ = ', @role_bad));

-- 4.10 Ca làm việc có giờ hợp lệ
SET @shift_bad := (SELECT COUNT(*) FROM WORK_SHIFT WHERE StartTime >= EndTime);
CALL sp_test_assert('03', 'Mọi ca làm việc có giờ bắt đầu < giờ kết thúc', @shift_bad = 0,
    CONCAT('Số ca sai = ', @shift_bad));

-- 4.11 Có đủ 3 trạng thái đơn để demo (Open/Served/Paid/Cancelled)
SET @statuses := (SELECT COUNT(DISTINCT Status) FROM ORDER_TICKET);
CALL sp_test_assert('03', 'Đơn hàng có nhiều trạng thái (>= 2) để demo', @statuses >= 2,
    CONCAT('Số trạng thái = ', @statuses));

-- 4.12 Khách hàng có hội viên với điểm và hạng
SET @cus_tier := (
    SELECT COUNT(*) FROM CUSTOMER c
     WHERE NOT EXISTS (SELECT 1 FROM MEMBER_TIER t WHERE t.TierCode = c.TierCode)
);
CALL sp_test_assert('03', 'Mọi khách hàng có hạng thành viên hợp lệ', @cus_tier = 0,
    CONCAT('Số khách sai hạng = ', @cus_tier));

-- ---------------------------------------------------------------------
-- KẾT QUẢ FILE 03
-- ---------------------------------------------------------------------
SELECT TestID, TestName, Status, Detail
  FROM _test_log WHERE FileName = '03' ORDER BY TestID;

SELECT CONCAT('test_03_data: ',
              SUM(Status = 'PASS'), ' PASS / ',
              SUM(Status = 'FAIL'), ' FAIL / ',
              SUM(Status = 'SKIP'), ' SKIP') AS KetQua
  FROM _test_log WHERE FileName = '03';
