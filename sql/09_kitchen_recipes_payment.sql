-- =====================================================================
-- 09_kitchen_recipes_payment.sql
-- NÂNG CẤP CSDL ĐANG CHẠY (không xoá dữ liệu)
--
--  1. Thêm vai trò 'Kitchen' vào USER_ACCOUNT.Role
--  2. Tạo bảng KITCHEN (subtype nhân viên bếp)
--  3. Thêm tài khoản bếp kitchen_lan / Bistro@2026
--  4. Bổ sung công thức nguyên liệu cho các món còn thiếu
--
-- Thanh toán tiền mặt / chuyển khoản dùng các cột sẵn có của INVOICE
-- (PaymentMethod ENUM đã có 'Cash' và 'Transfer', PaymentStatus có 'Unpaid').
-- Chạy được nhiều lần: các INSERT đều có điều kiện / INSERT IGNORE.
-- =====================================================================

-- Bắt buộc: script chứa tiếng Việt — đọc/ghi bằng utf8mb4 để không bị lỗi chữ
SET NAMES utf8mb4;

USE restaurant_cafe_db;

-- 1. Vai trò bếp -------------------------------------------------------
ALTER TABLE USER_ACCOUNT
  MODIFY Role ENUM('Manager','Cashier','Waiter','Kitchen','Admin') NOT NULL DEFAULT 'Cashier';

-- 2. Bảng KITCHEN ------------------------------------------------------
CREATE TABLE IF NOT EXISTS KITCHEN (
    EmployeeID      INT          PRIMARY KEY,
    KitchenStation  VARCHAR(50)  NOT NULL,
    Shift           ENUM('Morning','Afternoon','Evening') NOT NULL DEFAULT 'Morning',
    CONSTRAINT FK_KIT_Employee
        FOREIGN KEY (EmployeeID) REFERENCES EMPLOYEE(EmployeeID)
        ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB;

-- 3. Tài khoản bếp -----------------------------------------------------
INSERT INTO EMPLOYEE (EmployeeCode, FullName, Gender, DateOfBirth, Salary, HireDate, Status, SupervisorID)
SELECT 'EMP013', 'Đinh Thị Lan', 'Female', '1994-05-20', 10000000, '2023-02-01', 'Active', 1
 WHERE NOT EXISTS (SELECT 1 FROM EMPLOYEE WHERE EmployeeCode = 'EMP013');

INSERT INTO EMPLOYEE_PHONE (EmployeeID, PhoneType, PhoneNumber, IsPrimary)
SELECT e.EmployeeID, 'Mobile', '0924567893', 1
  FROM EMPLOYEE e
 WHERE e.EmployeeCode = 'EMP013'
   AND NOT EXISTS (SELECT 1 FROM EMPLOYEE_PHONE p WHERE p.EmployeeID = e.EmployeeID);

INSERT INTO KITCHEN (EmployeeID, KitchenStation, Shift)
SELECT e.EmployeeID, 'Bếp nóng', 'Morning'
  FROM EMPLOYEE e
 WHERE e.EmployeeCode = 'EMP013'
   AND NOT EXISTS (SELECT 1 FROM KITCHEN k WHERE k.EmployeeID = e.EmployeeID);

INSERT INTO USER_ACCOUNT (EmployeeID, Username, PasswordHash, Role, IsActive)
SELECT e.EmployeeID, 'kitchen_lan',
       '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263',
       'Kitchen', 1
  FROM EMPLOYEE e
 WHERE e.EmployeeCode = 'EMP013'
   AND NOT EXISTS (SELECT 1 FROM USER_ACCOUNT u WHERE u.Username = 'kitchen_lan');

-- 4. Công thức cho các món còn thiếu ----------------------------------
INSERT IGNORE INTO REQUIRES_INGREDIENT (ItemID, IngredientID, QuantityRequired, Unit) VALUES
(4, 9,  0.018, 'kg'),   -- Latte caramel
(4, 3,  0.200, 'lít'),
(4, 4,  0.010, 'kg'),
(5, 9,  0.018, 'kg'),   -- Espresso
(8, 7,  0.015, 'kg'),   -- Trà xanh mật ong
(8, 4,  0.010, 'kg'),
(8, 5,  0.200, 'kg'),
(11,11, 0.120, 'kg'),   -- Bún chả
(11,13, 0.030, 'kg'),
(12,15, 2.000, 'quả'),  -- Trứng ốp la bánh mì
(12,14, 1.000, 'cái'),
(14,11, 0.180, 'kg'),   -- Cơm tấm sườn
(14,15, 1.000, 'quả'),
(14,13, 0.030, 'kg'),
(15,10, 0.120, 'kg'),   -- Mì Ý bò băm
(15,13, 0.020, 'kg'),
(17,3,  0.150, 'lít'),  -- Panna cotta
(17,4,  0.020, 'kg'),
(18,9,  0.010, 'kg'),   -- Tiramisu
(18,3,  0.100, 'lít'),
(18,15, 1.000, 'quả'),
(18,4,  0.030, 'kg'),
(19,3,  0.100, 'lít'),  -- Kem brownie
(19,4,  0.030, 'kg'),
(20,3,  0.100, 'lít'),  -- Chè Thái
(20,4,  0.020, 'kg'),
(20,8,  0.030, 'kg'),
(21,1,  0.015, 'kg'),   -- Combo sinh viên
(21,2,  0.200, 'lon'),
(21,14, 1.000, 'cái'),
(22,1,  0.040, 'kg'),   -- Combo gia đình
(22,2,  0.400, 'lon'),
(22,10, 0.300, 'kg'),
(22,14, 2.000, 'cái'),
(22,5,  0.400, 'kg'),
(23,9,  0.036, 'kg'),   -- Combo tình yêu
(23,3,  0.300, 'lít'),
(23,4,  0.020, 'kg'),
(24,1,  0.025, 'kg'),   -- Cold brew
(24,5,  0.200, 'kg'),
(25,1,  0.020, 'kg'),   -- Americano
(25,5,  0.200, 'kg'),
(26,7,  0.020, 'kg'),   -- Trà đào long nhãn
(26,5,  0.200, 'kg'),
(26,8,  0.030, 'kg'),
(27,11, 0.100, 'kg'),   -- Bánh cuốn
(27,13, 0.020, 'kg'),
(28,12, 0.150, 'kg'),   -- Sushi cá ngừ
(28,13, 0.020, 'kg'),
(29,15, 1.000, 'quả'),  -- Bánh flan
(29,3,  0.100, 'lít'),
(29,4,  0.020, 'kg'),
(30,1,  0.015, 'kg'),   -- Combo trưa văn phòng
(30,2,  0.200, 'lon'),
(30,11, 0.120, 'kg'),
(30,5,  0.150, 'kg');

-- Kiểm tra kết quả -----------------------------------------------------
SELECT 'KITCHEN' AS TableName, COUNT(*) AS RowCount FROM KITCHEN
UNION ALL SELECT 'USER_ACCOUNT', COUNT(*) FROM USER_ACCOUNT
UNION ALL SELECT 'REQUIRES_INGREDIENT', COUNT(*) FROM REQUIRES_INGREDIENT
UNION ALL SELECT 'MENU_ITEM không có công thức',
  (SELECT COUNT(*) FROM MENU_ITEM mi
    WHERE NOT EXISTS (SELECT 1 FROM REQUIRES_INGREDIENT ri WHERE ri.ItemID = mi.ItemID));
