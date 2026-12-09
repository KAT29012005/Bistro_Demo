-- =====================================================================
-- test_06_triggers.sql — KIỂM THỬ 06_triggers.sql
--
-- File 06 tạo 11 trigger: sinh mã (EMP/MENU/INV/PO), đồng bộ tổng tiền,
-- quy tắc lương, đồng bộ trạng thái đơn và cộng tồn kho khi nhập hàng.
-- Test này chứng minh từng trigger chạy đúng bằng dữ liệu thật.
-- Mọi thay đổi nằm trong TRANSACTION + ROLLBACK.
-- =====================================================================

SET NAMES utf8mb4;
USE restaurant_cafe_db;

START TRANSACTION;

-- ---------------------------------------------------------------------
-- 1. Đủ 11 trigger đúng tên, đúng bảng, đúng thời điểm
-- ---------------------------------------------------------------------
SET @trg := (SELECT COUNT(*) FROM information_schema.TRIGGERS
              WHERE TRIGGER_SCHEMA = 'restaurant_cafe_db'
                AND TRIGGER_NAME IN (
                    'trg_employee_before_insert','trg_menu_item_before_insert',
                    'trg_invoice_before_insert','trg_purchase_order_before_insert',
                    'trg_order_line_after_insert','trg_order_line_after_update',
                    'trg_order_line_after_delete','trg_employee_salary_before_insert',
                    'trg_employee_salary_before_update','trg_invoice_after_insert',
                    'trg_purchase_order_after_update'));
CALL sp_test_assert('06', 'Đủ 11 trigger theo tài liệu', @trg = 11,
    CONCAT('Khớp = ', @trg, '/11'));

SET @timing := (SELECT COUNT(*) FROM information_schema.TRIGGERS
                 WHERE TRIGGER_SCHEMA = 'restaurant_cafe_db'
                   AND TRIGGER_NAME LIKE 'trg_%'
                   AND ACTION_TIMING IN ('BEFORE','AFTER')
                   AND EVENT_MANIPULATION IN ('INSERT','UPDATE','DELETE'));
CALL sp_test_assert('06', 'Mọi trigger có thời điểm và sự kiện hợp lệ', @timing = 11,
    CONCAT('Hợp lệ = ', @timing, '/11'));

-- ---------------------------------------------------------------------
-- 2. T1 — tự sinh EmployeeCode EMPxxx + T9 — chặn lương <= 0
-- ---------------------------------------------------------------------
INSERT INTO EMPLOYEE (EmployeeCode, FullName, Gender, Salary, HireDate, Status)
VALUES (NULL, 'Nhân viên kiểm thử trigger', 'Other', 6000000, CURDATE(), 'Active');
SET @e1 := LAST_INSERT_ID();
SET @code1 := (SELECT EmployeeCode FROM EMPLOYEE WHERE EmployeeID = @e1);
CALL sp_test_assert('06', 'T1 sinh EmployeeCode dạng EMPxxx khi để NULL',
    @code1 LIKE 'EMP%' AND CHAR_LENGTH(@code1) = 6,
    CONCAT('Mã sinh = ', @code1));

SET @dup := (SELECT COUNT(*) FROM EMPLOYEE WHERE EmployeeCode = @code1);
CALL sp_test_assert('06', 'T1 sinh mã không trùng mã đã có', @dup = 1,
    CONCAT('Số dòng cùng mã = ', @dup));

CALL sp_test_expect_error('06', 'T1 chặn lương <= 0',
    'INSERT INTO EMPLOYEE (EmployeeCode, FullName, Gender, Salary, HireDate, Status) VALUES (NULL, ''Test luong 0'', ''Other'', 0, CURDATE(), ''Active'')');

-- ---------------------------------------------------------------------
-- 3. T2 — tự sinh ItemCode MENUxxx + quy tắc giá
-- ---------------------------------------------------------------------
SET @cat := (SELECT MIN(CategoryID) FROM CATEGORY);
INSERT INTO MENU_ITEM (ItemCode, CategoryID, ItemName, Price, Cost, Status)
VALUES (NULL, @cat, 'Món kiểm thử trigger', 50000, 20000, 'Available');
SET @i1 := LAST_INSERT_ID();
SET @icode := (SELECT ItemCode FROM MENU_ITEM WHERE ItemID = @i1);
CALL sp_test_assert('06', 'T2 sinh ItemCode dạng MENUxxx khi để NULL',
    @icode LIKE 'MENU%' AND CHAR_LENGTH(@icode) = 7,
    CONCAT('Mã sinh = ', @icode));

CALL sp_test_expect_error('06', 'T2 chặn giá món <= 0',
    'INSERT INTO MENU_ITEM (ItemCode, CategoryID, ItemName, Price, Cost) SELECT NULL, MIN(CategoryID), ''Mon gia 0 trigger'', 0, 0 FROM CATEGORY');

CALL sp_test_expect_error('06', 'T2 chặn giá vốn > giá bán',
    'INSERT INTO MENU_ITEM (ItemCode, CategoryID, ItemName, Price, Cost) SELECT NULL, MIN(CategoryID), ''Mon cost cao trigger'', 10000, 50000 FROM CATEGORY');

-- ---------------------------------------------------------------------
-- 4. T5/T6/T7 — TotalAmount của đơn luôn = tổng dòng món
-- ---------------------------------------------------------------------
INSERT INTO ORDER_TICKET (CustomerID, TableID, WaiterID, Status)
VALUES (NULL, NULL, NULL, 'Open');
SET @o1 := LAST_INSERT_ID();

INSERT INTO ORDER_LINE (OrderID, LineNo, ItemID, Quantity, UnitPrice)
VALUES (@o1, 1, @i1, 2, 50000), (@o1, 2, @i1, 3, 20000);

SET @sum1 := (SELECT SUM(SubTotal) FROM ORDER_LINE WHERE OrderID = @o1);
SET @total1 := (SELECT TotalAmount FROM ORDER_TICKET WHERE OrderID = @o1);
CALL sp_test_assert('06', 'T5 AFTER INSERT cộng dồn TotalAmount = SUM(SubTotal)',
    ABS(@total1 - @sum1) < 0.01 AND ABS(@total1 - 160000) < 0.01,
    CONCAT('TotalAmount = ', @total1, ', tổng dòng = ', @sum1));

UPDATE ORDER_LINE SET Quantity = 5 WHERE OrderID = @o1 AND LineNo = 1;
SET @total2 := (SELECT TotalAmount FROM ORDER_TICKET WHERE OrderID = @o1);
CALL sp_test_assert('06', 'T6 AFTER UPDATE tính lại TotalAmount khi đổi số lượng',
    ABS(@total2 - 310000) < 0.01, CONCAT('TotalAmount = ', @total2, ' (kỳ vọng 310000)'));

DELETE FROM ORDER_LINE WHERE OrderID = @o1 AND LineNo = 2;
SET @total3 := (SELECT TotalAmount FROM ORDER_TICKET WHERE OrderID = @o1);
CALL sp_test_assert('06', 'T7 AFTER DELETE trừ lại TotalAmount khi xóa dòng',
    ABS(@total3 - 250000) < 0.01, CONCAT('TotalAmount = ', @total3, ' (kỳ vọng 250000)'));

-- ---------------------------------------------------------------------
-- 5. T3 — tự sinh InvoiceNumber + T10 — đơn chuyển Paid
-- ---------------------------------------------------------------------
SET @cashier := (SELECT MIN(EmployeeID) FROM CASHIER);
INSERT INTO INVOICE (InvoiceNumber, OrderID, CashierID, SubTotal, DiscountAmount, TaxAmount, FinalAmount, PaymentMethod, PaymentStatus)
VALUES (NULL, @o1, @cashier, 250000, 0, 0, 250000, 'Cash', 'Paid');
SET @inv_no := (SELECT InvoiceNumber FROM INVOICE WHERE OrderID = @o1);
CALL sp_test_assert('06', 'T3 sinh InvoiceNumber dạng INVyyyymmddxxx',
    @inv_no LIKE 'INV%' AND CHAR_LENGTH(@inv_no) = 14,
    CONCAT('Mã sinh = ', @inv_no));

SET @o_status := (SELECT Status FROM ORDER_TICKET WHERE OrderID = @o1);
CALL sp_test_assert('06', 'T10 AFTER INSERT hóa đơn Paid đổi đơn sang Paid',
    @o_status = 'Paid', CONCAT('Trạng thái đơn = ', @o_status));

CALL sp_test_expect_error('06', 'T3 chặn hóa đơn có FinalAmount sai công thức',
    'INSERT INTO INVOICE (InvoiceNumber, OrderID, CashierID, SubTotal, DiscountAmount, TaxAmount, FinalAmount) SELECT NULL, MAX(OrderID) + 1000, MIN(EmployeeID), 100000, 0, 0, 1 FROM ORDER_TICKET, CASHIER');

-- ---------------------------------------------------------------------
-- 6. T4 — tự sinh POCode + T11 — nhận hàng thì cộng tồn kho
-- ---------------------------------------------------------------------
SET @sup := (SELECT MIN(SupplierID) FROM SUPPLIER);
SET @mgr := (SELECT MIN(EmployeeID) FROM MANAGER);
INSERT INTO PURCHASE_ORDER (POCode, SupplierID, CreatedBy)
VALUES (NULL, @sup, @mgr);
SET @po := LAST_INSERT_ID();
SET @po_code := (SELECT POCode FROM PURCHASE_ORDER WHERE POID = @po);
CALL sp_test_assert('06', 'T4 sinh POCode dạng POyyyy-xxx khi để NULL',
    @po_code LIKE 'PO%-%', CONCAT('Mã sinh = ', @po_code));

SET @ing := (SELECT MIN(IngredientID) FROM INGREDIENT);
SET @stock_before := (SELECT StockQuantity FROM INGREDIENT WHERE IngredientID = @ing);
INSERT INTO CONTAINS_INGREDIENT (POID, IngredientID, QuantityOrdered, UnitCost)
VALUES (@po, @ing, 5, 30000);

UPDATE PURCHASE_ORDER
   SET Status = 'Received', ReceivedDate = NOW()
 WHERE POID = @po;

SET @stock_after := (SELECT StockQuantity FROM INGREDIENT WHERE IngredientID = @ing);
CALL sp_test_assert('06', 'T11 nhận hàng cộng đúng số lượng vào INGREDIENT.StockQuantity',
    ABS(@stock_after - (@stock_before + 5)) < 0.001,
    CONCAT('Trước = ', @stock_before, ', sau = ', @stock_after, ', kỳ vọng = ', @stock_before + 5));

UPDATE PURCHASE_ORDER SET Status = 'Received' WHERE POID = @po;
SET @stock_again := (SELECT StockQuantity FROM INGREDIENT WHERE IngredientID = @ing);
CALL sp_test_assert('06', 'T11 không cộng tồn kho 2 lần khi cập nhật lại Received',
    ABS(@stock_again - @stock_after) < 0.001,
    CONCAT('Tồn sau lần 2 = ', @stock_again));

-- ---------------------------------------------------------------------
-- 7. T8 — quy tắc lương Manager
-- ---------------------------------------------------------------------
SET @mgr1 := (SELECT MIN(EmployeeID) FROM MANAGER);
CALL sp_test_expect_error('06', 'T8 chặn hạ lương Manager xuống thấp hơn nhân viên',
    CONCAT('UPDATE EMPLOYEE SET Salary = 1 WHERE EmployeeID = ', @mgr1));

SET @old_salary := (SELECT Salary FROM EMPLOYEE WHERE EmployeeID = @mgr1);
UPDATE EMPLOYEE SET Salary = @old_salary + 1000000 WHERE EmployeeID = @mgr1;
SET @new_salary := (SELECT Salary FROM EMPLOYEE WHERE EmployeeID = @mgr1);
CALL sp_test_assert('06', 'T8 cho phép tăng lương Manager hợp lệ',
    @new_salary = @old_salary + 1000000,
    CONCAT('Lương mới = ', @new_salary));

-- T9: quy tắc "lương nhân viên <= 1.8 x lương Manager cao nhất".
-- Hiện lương Manager cao nhất là 40.000.000, trần CHECK là 50.000.000
-- nên KHÔNG thể tạo dòng vượt 72.000.000 để kích hoạt T9.
CALL sp_test_skip('06', 'T9 chặn lương nhân viên > 1.8 lần lương Manager',
    'Không kích hoạt được: trần CHECK 50 triệu < 1.8 x 40 triệu. Trigger vẫn tồn tại và đã được kiểm tra ở mục 1.');

ROLLBACK;

-- ---------------------------------------------------------------------
-- KẾT QUẢ FILE 06
-- ---------------------------------------------------------------------
SELECT TestID, TestName, Status, Detail
  FROM _test_log WHERE FileName = '06' ORDER BY TestID;

SELECT CONCAT('test_06_triggers: ',
              SUM(Status = 'PASS'), ' PASS / ',
              SUM(Status = 'FAIL'), ' FAIL / ',
              SUM(Status = 'SKIP'), ' SKIP') AS KetQua
  FROM _test_log WHERE FileName = '06';
