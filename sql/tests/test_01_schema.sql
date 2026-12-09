-- =====================================================================
-- test_01_schema.sql — KIỂM THỬ 01_create_database.sql
--
-- File 01 tạo: database + 25 bảng + khóa chính/khóa ngoại + UNIQUE +
--              NOT NULL + DEFAULT + CHECK + cột sinh tự động + 45 index.
-- Test này chứng minh:
--   (1) Đủ 25 bảng, đúng engine, đúng charset
--   (2) Mọi bảng có khóa chính, có đủ FK / CHECK / INDEX
--   (3) CHECK chặn được dữ liệu sai (salary, giá, giờ ca, khuyến mãi...)
--   (4) FK, UNIQUE, NOT NULL chặn được dữ liệu sai
--   (5) Cột sinh (SubTotal) tự tính đúng
-- Mọi INSERT thử đều nằm trong TRANSACTION và ROLLBACK → không đổi dữ liệu.
-- =====================================================================

SET NAMES utf8mb4;
USE restaurant_cafe_db;

START TRANSACTION;

-- ---------------------------------------------------------------------
-- 1. Database đúng bảng mã
-- ---------------------------------------------------------------------
SET @charset := (
    SELECT COUNT(*) FROM information_schema.SCHEMATA
     WHERE SCHEMA_NAME = 'restaurant_cafe_db'
       AND DEFAULT_CHARACTER_SET_NAME = 'utf8mb4'
       AND DEFAULT_COLLATION_NAME = 'utf8mb4_unicode_ci'
);
CALL sp_test_assert('01', 'Database dùng utf8mb4 / utf8mb4_unicode_ci', @charset = 1,
    CONCAT('SCHEMATA khớp = ', @charset));

-- ---------------------------------------------------------------------
-- 2. Đủ 25 bảng lõi do file 01 tạo
-- ---------------------------------------------------------------------
SET @core := (
    SELECT COUNT(*) FROM information_schema.TABLES
     WHERE TABLE_SCHEMA = 'restaurant_cafe_db'
       AND TABLE_TYPE = 'BASE TABLE'
       AND TABLE_NAME IN (
           'EMPLOYEE','EMPLOYEE_PHONE','USER_ACCOUNT','MANAGER','CASHIER','WAITER',
           'KITCHEN','WORK_SHIFT','WORKS_IN','ZONE','DINING_TABLE','CATEGORY',
           'MENU_ITEM','MENU_ITEM_TAG','CUSTOMER','ORDER_TICKET','ORDER_LINE',
           'PROMOTION','APPLIES_PROMO','INVOICE','SUPPLIER','INGREDIENT',
           'REQUIRES_INGREDIENT','PURCHASE_ORDER','CONTAINS_INGREDIENT')
);
CALL sp_test_assert('01', 'Đủ 25 bảng lõi của file 01', @core = 25,
    CONCAT('Tìm thấy ', @core, '/25 bảng'));

-- ---------------------------------------------------------------------
-- 3. Mọi bảng đều có khóa chính
-- ---------------------------------------------------------------------
SET @no_pk := (
    SELECT COUNT(*) FROM information_schema.TABLES t
     WHERE t.TABLE_SCHEMA = 'restaurant_cafe_db'
       AND t.TABLE_TYPE = 'BASE TABLE'
       AND NOT EXISTS (
           SELECT 1 FROM information_schema.TABLE_CONSTRAINTS c
            WHERE c.TABLE_SCHEMA = t.TABLE_SCHEMA
              AND c.TABLE_NAME = t.TABLE_NAME
              AND c.CONSTRAINT_TYPE = 'PRIMARY KEY')
);
CALL sp_test_assert('01', 'Mọi bảng đều có PRIMARY KEY', @no_pk = 0,
    CONCAT('Số bảng thiếu PK = ', @no_pk));

-- ---------------------------------------------------------------------
-- 4. Đủ số khóa ngoại, CHECK và index
-- ---------------------------------------------------------------------
SET @fk := (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
             WHERE TABLE_SCHEMA = 'restaurant_cafe_db' AND CONSTRAINT_TYPE = 'FOREIGN KEY');
CALL sp_test_assert('01', 'Có >= 30 khóa ngoại FOREIGN KEY', @fk >= 30,
    CONCAT('Thực tế = ', @fk, ' FK'));

SET @chk := (SELECT COUNT(*) FROM information_schema.CHECK_CONSTRAINTS
              WHERE CONSTRAINT_SCHEMA = 'restaurant_cafe_db');
CALL sp_test_assert('01', 'Có >= 25 ràng buộc CHECK', @chk >= 25,
    CONCAT('Thực tế = ', @chk, ' CHECK'));

SET @idx := (SELECT COUNT(*) FROM information_schema.STATISTICS
              WHERE TABLE_SCHEMA = 'restaurant_cafe_db' AND INDEX_NAME LIKE 'IDX\_%');
CALL sp_test_assert('01', 'Có >= 41 index tối ưu (IDX_...)', @idx >= 41,
    CONCAT('Thực tế = ', @idx, ' index'));

-- ---------------------------------------------------------------------
-- 5. Toàn bộ bảng dùng InnoDB (cần cho FK + transaction)
-- ---------------------------------------------------------------------
SET @non_innodb := (SELECT COUNT(*) FROM information_schema.TABLES
                     WHERE TABLE_SCHEMA = 'restaurant_cafe_db'
                       AND TABLE_TYPE = 'BASE TABLE'
                       AND ENGINE <> 'InnoDB');
CALL sp_test_assert('01', 'Mọi bảng dùng ENGINE=InnoDB', @non_innodb = 0,
    CONCAT('Số bảng khác InnoDB = ', @non_innodb));

-- ---------------------------------------------------------------------
-- 6. CHECK trên 1 cột: lương nhân viên
-- ---------------------------------------------------------------------
CALL sp_test_expect_error('01', 'CHECK CHK_EMP_Salary_Positive chặn Salary = -1',
    'INSERT INTO EMPLOYEE (EmployeeCode, FullName, Gender, Salary, HireDate, Status) VALUES (NULL, ''Test CK'', ''Other'', -1, CURDATE(), ''Active'')');

CALL sp_test_expect_error('01', 'CHECK CHK_EMP_Salary_Range chặn Salary > 50 triệu',
    'INSERT INTO EMPLOYEE (EmployeeCode, FullName, Gender, Salary, HireDate, Status) VALUES (NULL, ''Test CK2'', ''Other'', 90000000, CURDATE(), ''Active'')');

CALL sp_test_expect_error('01', 'CHECK CHK_EPH_Primary_Flag chặn IsPrimary = 2',
    'INSERT INTO EMPLOYEE_PHONE (EmployeeID, PhoneType, PhoneNumber, IsPrimary) SELECT MIN(EmployeeID), ''Other'', ''0900000000'', 2 FROM EMPLOYEE');

-- Tạo 1 nhân viên tạm để có EmployeeID chưa có tài khoản (mọi nhân viên thật đã có tài khoản)
INSERT INTO EMPLOYEE (EmployeeCode, FullName, Gender, Salary, HireDate, Status)
VALUES (NULL, 'Nhân viên test username', 'Other', 6000000, CURDATE(), 'Active');
SET @e_tmp := LAST_INSERT_ID();
CALL sp_test_expect_error('01', 'CHECK CHK_UAC_Username_Length chặn username < 4 ký tự',
    CONCAT('INSERT INTO USER_ACCOUNT (EmployeeID, Username, PasswordHash, Role) VALUES (', @e_tmp, ', ''abc'', ''x'', ''Waiter'')'));

CALL sp_test_expect_error('01', 'CHECK CHK_MI_Price_Positive chặn Price = 0',
    'INSERT INTO MENU_ITEM (ItemCode, CategoryID, ItemName, Price, Cost) SELECT NULL, MIN(CategoryID), ''Mon test gia 0'', 0, 0 FROM CATEGORY');

CALL sp_test_expect_error('01', 'CHECK CHK_MI_Price_Cost chặn Cost > Price',
    'INSERT INTO MENU_ITEM (ItemCode, CategoryID, ItemName, Price, Cost) SELECT NULL, MIN(CategoryID), ''Mon test cost cao'', 10000, 20000 FROM CATEGORY');

CALL sp_test_expect_error('01', 'CHECK CHK_TBL_Capacity chặn Capacity = 0',
    'INSERT INTO DINING_TABLE (TableNumber, ZoneID, Capacity) SELECT ''TST99'', MIN(ZoneID), 0 FROM ZONE');

CALL sp_test_expect_error('01', 'CHECK CHK_ZNE_Capacity chặn Capacity = 0 (ZONE)',
    'INSERT INTO ZONE (ZoneName, Capacity) VALUES (''Zone Test'', 0)');

CALL sp_test_expect_error('01', 'CHECK CHK_OL_Quantity chặn Quantity = 0',
    'INSERT INTO ORDER_LINE (OrderID, LineNo, ItemID, Quantity, UnitPrice) SELECT MIN(OrderID), 999, MIN(ItemID), 0, 10000 FROM ORDER_TICKET, MENU_ITEM');

CALL sp_test_expect_error('01', 'CHECK CHK_WKI_Hours chặn HoursWorked = 30 (> 24)',
    'INSERT INTO WORKS_IN (EmployeeID, ZoneID, WorkDate, HoursWorked) SELECT MIN(EmployeeID), MIN(ZoneID), CURDATE(), 30 FROM EMPLOYEE, ZONE');

CALL sp_test_expect_error('01', 'CHECK CHK_CUS_Points chặn LoyaltyPoints âm',
    'INSERT INTO CUSTOMER (CustomerName, LoyaltyPoints) VALUES (''Khach test'', -5)');

CALL sp_test_expect_error('01', 'CHECK CHK_CUS_Email_Format chặn email sai định dạng',
    'INSERT INTO CUSTOMER (CustomerName, Email) VALUES (''Khach email sai'', ''khong-phai-email'')');

CALL sp_test_expect_error('01', 'CHECK CHK_CI_Cost chặn UnitCost âm',
    'INSERT INTO CONTAINS_INGREDIENT (POID, IngredientID, QuantityOrdered, UnitCost) SELECT MIN(POID), MIN(IngredientID), 1, -5 FROM PURCHASE_ORDER, INGREDIENT');

-- ---------------------------------------------------------------------
-- 7. CHECK trên 2 cột: giờ ca và ngày khuyến mãi
-- ---------------------------------------------------------------------
CALL sp_test_expect_error('01', 'CHECK CHK_WKS_Time_Order chặn StartTime >= EndTime',
    'INSERT INTO WORK_SHIFT (EmployeeID, ShiftDate, StartTime, EndTime) SELECT MIN(EmployeeID), CURDATE(), ''18:00:00'', ''09:00:00'' FROM EMPLOYEE');

CALL sp_test_expect_error('01', 'CHECK CHK_PRM_Date_Order chặn StartDate >= EndDate',
    'INSERT INTO PROMOTION (PromoCode, PromoName, DiscountType, DiscountValue, StartDate, EndDate) VALUES (''TESTDATE'', ''KM test'', ''Percent'', 10, ''2026-12-31'', ''2026-01-01'')');

CALL sp_test_expect_error('01', 'CHECK CHK_PRM_Discount_Pct chặn Percent > 100',
    'INSERT INTO PROMOTION (PromoCode, PromoName, DiscountType, DiscountValue, StartDate, EndDate) VALUES (''TESTPCT'', ''KM test'', ''Percent'', 150, ''2026-01-01'', ''2026-12-31'')');

-- ---------------------------------------------------------------------
-- 8. CHECK trên 3 cột: hóa đơn phải cân số tiền
-- ---------------------------------------------------------------------
CALL sp_test_expect_error('01',
    'CHECK CHK_INV_Amounts + trigger chặn FinalAmount sai công thức',
    'INSERT INTO INVOICE (InvoiceNumber, OrderID, CashierID, SubTotal, DiscountAmount, TaxAmount, FinalAmount, PaymentMethod, PaymentStatus) SELECT NULL, MIN(o.OrderID), (SELECT MIN(EmployeeID) FROM CASHIER), 100000, 0, 0, 50000, ''Cash'', ''Unpaid'' FROM ORDER_TICKET o WHERE o.OrderID NOT IN (SELECT OrderID FROM INVOICE)');

-- ---------------------------------------------------------------------
-- 9. Khóa ngoại, UNIQUE, NOT NULL
-- ---------------------------------------------------------------------
CALL sp_test_expect_error('01', 'FK chặn ZoneID không tồn tại',
    'INSERT INTO DINING_TABLE (TableNumber, ZoneID) VALUES (''TST98'', 99999)');

CALL sp_test_expect_error('01', 'FK chặn Menu Item của Category không tồn tại',
    'INSERT INTO MENU_ITEM (ItemCode, CategoryID, ItemName, Price, Cost) VALUES (NULL, 99999, ''Mon test FK'', 10000, 5000)');

CALL sp_test_expect_error('01', 'UNIQUE chặn trùng tên khu vực',
    'INSERT INTO ZONE (ZoneName, Capacity) SELECT ZoneName, 10 FROM ZONE LIMIT 1');

CALL sp_test_expect_error('01', 'UNIQUE chặn 2 hóa đơn cho cùng 1 đơn',
    'INSERT INTO INVOICE (InvoiceNumber, OrderID, CashierID, SubTotal, DiscountAmount, TaxAmount, FinalAmount, PaymentMethod, PaymentStatus) SELECT NULL, OrderID, CashierID, SubTotal, DiscountAmount, TaxAmount, FinalAmount, PaymentMethod, ''Unpaid'' FROM INVOICE LIMIT 1');

CALL sp_test_expect_error('01', 'NOT NULL chặn ZoneName rỗng (NULL)',
    'INSERT INTO ZONE (ZoneName, Capacity) VALUES (NULL, 10)');

-- ---------------------------------------------------------------------
-- 10. Cột sinh tự động: ORDER_LINE.SubTotal = Quantity * UnitPrice
-- ---------------------------------------------------------------------
SET @gen_ok := (
    SELECT COUNT(*) FROM ORDER_LINE
     WHERE ABS(SubTotal - Quantity * UnitPrice) > 0.001
);
CALL sp_test_assert('01', 'Cột sinh ORDER_LINE.SubTotal = Quantity * UnitPrice',
    @gen_ok = 0, CONCAT('Số dòng lệch = ', @gen_ok));

SET @gen_ci := (
    SELECT COUNT(*) FROM CONTAINS_INGREDIENT
     WHERE ABS(SubTotal - QuantityOrdered * UnitCost) > 0.001
);
CALL sp_test_assert('01', 'Cột sinh CONTAINS_INGREDIENT.SubTotal đúng',
    @gen_ci = 0, CONCAT('Số dòng lệch = ', @gen_ci));

-- ---------------------------------------------------------------------
-- 11. Quy tắc xóa của khóa ngoại đệ quy (SET NULL / CASCADE)
-- ---------------------------------------------------------------------
SET @rules := (
    SELECT COUNT(*) FROM information_schema.REFERENTIAL_CONSTRAINTS
     WHERE CONSTRAINT_SCHEMA = 'restaurant_cafe_db'
       AND CONSTRAINT_NAME IN ('FK_EMP_Supervisor','FK_CAT_Parent')
       AND DELETE_RULE = 'SET NULL'
);
CALL sp_test_assert('01', 'FK đệ quy EMPLOYEE/CATEGORY dùng ON DELETE SET NULL',
    @rules = 2, CONCAT('Khớp = ', @rules, '/2'));

SET @cascade := (
    SELECT COUNT(*) FROM information_schema.REFERENTIAL_CONSTRAINTS
     WHERE CONSTRAINT_SCHEMA = 'restaurant_cafe_db'
       AND CONSTRAINT_NAME IN ('FK_OL_Order','FK_MGR_Employee','FK_EPH_Employee')
       AND DELETE_RULE = 'CASCADE'
);
CALL sp_test_assert('01', 'Bảng con (ORDER_LINE, MANAGER, EMPLOYEE_PHONE) dùng ON DELETE CASCADE',
    @cascade = 3, CONCAT('Khớp = ', @cascade, '/3'));

-- ---------------------------------------------------------------------
-- 12. Khóa chính tự tăng
-- ---------------------------------------------------------------------
SET @ai := (
    SELECT COUNT(*) FROM information_schema.COLUMNS
     WHERE TABLE_SCHEMA = 'restaurant_cafe_db'
       AND TABLE_NAME = 'EMPLOYEE' AND COLUMN_NAME = 'EmployeeID'
       AND EXTRA LIKE '%auto_increment%'
);
CALL sp_test_assert('01', 'EMPLOYEE.EmployeeID là AUTO_INCREMENT', @ai = 1,
    CONCAT('Khớp = ', @ai));

ROLLBACK;

-- ---------------------------------------------------------------------
-- KẾT QUẢ FILE 01
-- ---------------------------------------------------------------------
SELECT TestID, TestName, Status, Detail
  FROM _test_log WHERE FileName = '01' ORDER BY TestID;

SELECT CONCAT('test_01_schema: ',
              SUM(Status = 'PASS'), ' PASS / ',
              SUM(Status = 'FAIL'), ' FAIL / ',
              SUM(Status = 'SKIP'), ' SKIP') AS KetQua
  FROM _test_log WHERE FileName = '01';
