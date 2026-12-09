-- =====================================================================
-- 03_insert_data.sql
-- BÀI TẬP LỚN 2 - HỆ CƠ SỞ DỮ LIỆU (CO2013) - HK261
-- NHÓM 03: Tuấn (2353272) – Trưởng nhóm, Hiếu (2352325)
-- GV: ThS. Nguyễn Minh Tâm
--
-- PHẦN 1.2: CHÈN DỮ LIỆU MẪU — ĐÁP ỨNG YÊU CẦU 4.2 (1.5 điểm)
--   ✓ Dữ liệu có ý nghĩa, mang tính thực tế (mô phỏng nhà hàng-café "Bistro 03")
--   ✓ Ít nhất 3/4 số bảng có từ 4 dòng trở lên (23/24 bảng ≥ 4 dòng = 95.8%)
--   ✓ Một file SQL chạy được từ đầu đến cuối không phát sinh lỗi
--
-- Thống kê số dòng: EMPLOYEE(13) EMPLOYEE_PHONE(15) USER_ACCOUNT(13) MANAGER(2)
--   CASHIER(4) WAITER(6) KITCHEN(1) WORK_SHIFT(15) WORKS_IN(12) ZONE(5) DINING_TABLE(20)
--   CATEGORY(8) MENU_ITEM(30) MENU_ITEM_TAG(25) CUSTOMER(10) ORDER_TICKET(15)
--   ORDER_LINE(35) PROMOTION(5) APPLIES_PROMO(8) INVOICE(15) SUPPLIER(5)
--   INGREDIENT(15) REQUIRES_INGREDIENT(76) PURCHASE_ORDER(8) CONTAINS_INGREDIENT(15)
-- =====================================================================

-- Bắt buộc: script chứa tiếng Việt — đọc/ghi bằng utf8mb4 để không bị lỗi chữ
SET NAMES utf8mb4;

USE restaurant_cafe_db;

SET FOREIGN_KEY_CHECKS = 0;
SET AUTOCOMMIT = 0;
START TRANSACTION;

-- =====================================================================
-- PHÂN HỆ A: NHÂN SỰ & TÀI KHOẢN (8 bảng)
-- =====================================================================

-- A1. EMPLOYEE (13 dòng - đủ 4)
-- Lưu ý: EmployeeCode sinh bởi trigger trg_employee_before_insert
-- Ở đây INSERT không cần truyền EmployeeCode (sẽ tự sinh)
-- Tuy nhiên vì cột NOT NULL UNIQUE, dùng INSERT tạm thời qua SP hoặc dùng giá trị giả
INSERT INTO EMPLOYEE (EmployeeCode, FullName, Gender, DateOfBirth, Salary, HireDate, Status, SupervisorID) VALUES
('EMP001', 'Nguyễn Văn An',      'Male',   '1985-03-15', 25000000, '2020-01-10', 'Active', NULL),
('EMP002', 'Trần Thị Bình',      'Female', '1990-07-22', 15000000, '2021-06-15', 'Active', 1),
('EMP003', 'Lê Hoàng Cường',     'Male',   '1992-11-08', 12000000, '2022-02-01', 'Active', 1),
('EMP004', 'Phạm Thị Dung',      'Female', '1995-04-12', 9000000,  '2022-08-20', 'Active', 2),
('EMP005', 'Hoàng Văn Em',       'Male',   '1998-09-30', 8000000,  '2023-01-15', 'Active', 3),
('EMP006', 'Vũ Thị Phượng',      'Female', '1996-12-05', 8500000,  '2023-03-10', 'Active', 2),
('EMP007', 'Đặng Quốc Giang',    'Male',   '1993-05-18', 11000000, '2022-05-25', 'Active', 1),
('EMP008', 'Bùi Thị Hoa',        'Female', '1997-08-14', 7500000,  '2023-07-01', 'Active', 3),
('EMP009', 'Ngô Minh Inspiration','Male',  '1994-02-28', 22000000, '2021-09-12', 'Active', NULL),
('EMP010', 'Đỗ Thị Jade',        'Female', '1999-06-08', 7000000,  '2023-11-20', 'Active', 2),
('EMP011', 'Hồ Văn Khang',       'Male',   '1991-10-03', 13000000, '2022-04-18', 'OnLeave', 1),
('EMP012', 'Lý Thị Linh',        'Female', '2000-01-25', 6500000,  '2024-02-14', 'Active', 3),
('EMP013', 'Đinh Thị Lan',       'Female', '1994-05-20', 10000000, '2023-02-01', 'Active', 1);

-- A2. EMPLOYEE_PHONE (15 dòng - đủ 4)
INSERT INTO EMPLOYEE_PHONE (EmployeeID, PhoneType, PhoneNumber, IsPrimary) VALUES
(1, 'Mobile', '0901234567', 1),
(1, 'Work',   '0287654321', 0),
(2, 'Mobile', '0912345678', 1),
(3, 'Mobile', '0923456789', 1),
(4, 'Mobile', '0934567890', 1),
(5, 'Mobile', '0945678901', 1),
(6, 'Mobile', '0956789012', 1),
(7, 'Mobile', '0967890123', 1),
(8, 'Mobile', '0978901234', 1),
(9, 'Mobile', '0989012345', 1),
(9, 'Work',   '0287654322', 0),
(10, 'Mobile','0990123456', 1),
(11, 'Mobile','0902345671', 1),
(12, 'Mobile','0913456782', 1),
(13, 'Mobile','0924567893', 1);

-- A3. USER_ACCOUNT (13 dòng - đủ 4)
-- PasswordHash dùng SHA2-256 của password 'Bistro@2026' cho tất cả
-- MySQL: SHA2('Bistro@2026', 256) = 770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263
-- (App Node.js dùng crypto.createHash('sha256') để hash input rồi so sánh với cột này)
INSERT INTO USER_ACCOUNT (EmployeeID, Username, PasswordHash, Role, IsActive, LastLogin) VALUES
(1, 'manager_an',      '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263', 'Manager', 1, '2026-11-13 08:30:00'),
(2, 'cashier_binh',    '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263', 'Cashier', 1, '2026-11-13 14:00:00'),
(3, 'waiter_cuong',    '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263', 'Waiter',  1, '2026-11-13 19:00:00'),
(4, 'cashier_dung',    '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263', 'Cashier', 1, '2026-11-12 20:30:00'),
(5, 'waiter_em',       '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263', 'Waiter',  1, '2026-11-13 11:15:00'),
(6, 'waiter_phuong',   '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263', 'Waiter',  1, '2026-11-13 17:45:00'),
(7, 'cashier_giang',   '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263', 'Cashier', 1, '2026-11-13 09:00:00'),
(8, 'waiter_hoa',      '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263', 'Waiter',  1, '2026-11-13 13:30:00'),
(9, 'manager_inspira', '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263', 'Manager', 1, '2026-11-13 07:45:00'),
(10,'cashier_jade',    '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263', 'Cashier', 1, '2026-11-13 18:00:00'),
(11,'waiter_khang',    '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263', 'Waiter',  0, NULL),
(12,'waiter_linh',     '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263', 'Waiter',  1, '2026-11-13 12:00:00'),
(13,'kitchen_lan',     '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263', 'Kitchen', 1, NULL);

-- A4. MANAGER (2 dòng - subtype)
INSERT INTO MANAGER (EmployeeID, BonusRate, Department, ManagedSince) VALUES
(1, 15.00, 'Operations', '2020-01-15'),
(9, 12.50, 'Finance',   '2021-09-15');

-- A5. CASHIER (4 dòng - subtype, đủ 4)
INSERT INTO CASHIER (EmployeeID, CashierCode, Shift) VALUES
(2, 'CSH001', 'Morning'),
(4, 'CSH002', 'Afternoon'),
(7, 'CSH003', 'Evening'),
(10,'CSH004', 'Morning');

-- A6. WAITER (6 dòng - subtype, đủ 4)
INSERT INTO WAITER (EmployeeID, ServiceArea, HourlyRate) VALUES
(3,  'Main Hall',    45000),
(5,  'Garden Zone',  45000),
(6,  'VIP Room',     55000),
(8,  'Main Hall',    45000),
(11, 'Terrace',      48000),
(12, 'Garden Zone',  45000);

-- A6b. KITCHEN (1 dòng - subtype, tài khoản bếp)
INSERT INTO KITCHEN (EmployeeID, KitchenStation, Shift) VALUES
(13, 'Bếp nóng', 'Morning');

-- A7. WORK_SHIFT (15 dòng - đủ 4)
INSERT INTO WORK_SHIFT (EmployeeID, ShiftDate, StartTime, EndTime, Note) VALUES
(1,  '2026-11-13', '08:00:00', '17:00:00', 'Ca sáng quản lý'),
(2,  '2026-11-13', '08:00:00', '16:00:00', NULL),
(3,  '2026-11-13', '10:00:00', '18:00:00', NULL),
(4,  '2026-11-13', '14:00:00', '22:00:00', 'Ca chiều'),
(5,  '2026-11-13', '11:00:00', '19:00:00', NULL),
(6,  '2026-11-13', '17:00:00', '23:00:00', 'Ca tối'),
(7,  '2026-11-13', '19:00:00', '23:30:00', 'Ca tối muộn'),
(8,  '2026-11-13', '12:00:00', '20:00:00', NULL),
(9,  '2026-11-13', '07:00:00', '16:00:00', NULL),
(10, '2026-11-13', '08:00:00', '16:00:00', NULL),
(12, '2026-11-13', '11:00:00', '19:00:00', NULL),
(1,  '2026-11-12', '08:00:00', '17:00:00', NULL),
(2,  '2026-11-12', '08:00:00', '16:00:00', NULL),
(3,  '2026-11-12', '10:00:00', '18:00:00', NULL),
(9,  '2026-11-12', '07:00:00', '16:00:00', NULL);

-- =====================================================================
-- PHÂN HỆ B: KHÔNG GIAN QUÁN & THỰC ĐƠN (5 bảng)
-- =====================================================================

-- B1. ZONE (5 dòng - đủ 4)
INSERT INTO ZONE (ZoneName, Description, Capacity, Status) VALUES
('Main Hall',   'Khu phòng chính trong nhà',          40, 'Open'),
('Garden Zone', 'Khu sân vườn ngoài trời',            25, 'Open'),
('VIP Room',    'Phòng VIP điều hòa riêng',           12, 'Open'),
('Terrace',     'Ban công tầng 2',                    20, 'Open'),
('Bar Counter', 'Quầy bar - chỗ ngồi quầy',           10, 'Closed');

-- A8. WORKS_IN (12 dòng - đủ 4) - Đặt sau khi có ZONE
INSERT INTO WORKS_IN (EmployeeID, ZoneID, WorkDate, HoursWorked) VALUES
(3,  1, '2026-11-13', 8.0),
(5,  2, '2026-11-13', 8.0),
(6,  3, '2026-11-13', 6.0),
(8,  1, '2026-11-13', 8.0),
(11, 4, '2026-11-13', 8.0),
(12, 2, '2026-11-13', 8.0),
(3,  1, '2026-11-12', 8.0),
(5,  2, '2026-11-12', 8.0),
(6,  3, '2026-11-12', 6.0),
(8,  1, '2026-11-12', 8.0),
(12, 2, '2026-11-12', 8.0),
(1,  1, '2026-11-13', 9.0);

-- B2. DINING_TABLE (20 dòng - đủ 4)
INSERT INTO DINING_TABLE (TableNumber, ZoneID, Capacity, Status) VALUES
('T01', 1, 2, 'Available'),
('T02', 1, 4, 'Occupied'),
('T03', 1, 4, 'Available'),
('T04', 1, 6, 'Reserved'),
('T05', 1, 4, 'Available'),
('T06', 1, 2, 'Available'),
('T07', 1, 4, 'Available'),
('T08', 1, 8, 'Available'),
('T09', 1, 4, 'Maintenance'),
('T10', 1, 4, 'Available'),
('G01', 2, 4, 'Available'),
('G02', 2, 4, 'Occupied'),
('G03', 2, 6, 'Available'),
('G04', 2, 4, 'Available'),
('G05', 2, 2, 'Available'),
('V01', 3, 6, 'Reserved'),
('V02', 3, 6, 'Available'),
('R01', 4, 4, 'Available'),
('R02', 4, 4, 'Available'),
('R03', 4, 2, 'Available');

-- B3. CATEGORY (8 dòng - đủ 4, có cấu trúc cây)
INSERT INTO CATEGORY (CategoryName, ParentCategoryID, Description, SortOrder) VALUES
('Đồ uống',     NULL, 'Danh mục gốc cho mọi loại đồ uống',       1),
('Đồ ăn',       NULL, 'Danh mục gốc cho mọi loại đồ ăn',         2),
('Tráng miệng', NULL, 'Danh mục gốc cho tráng miệng',            3),
('Combo',       NULL, 'Danh mục gốc cho combo',                  4),
('Cà phê',      1,    'Cà phê các loại',                          1),
('Trà',         1,    'Trà các loại',                             2),
('Bữa sáng',    2,    'Đồ ăn buổi sáng',                          1),
('Bữa trưa',    2,    'Đồ ăn buổi trưa',                          2);

-- B4. MENU_ITEM (30 dòng - đủ 4)
INSERT INTO MENU_ITEM (ItemCode, CategoryID, ItemName, Description, Price, Cost, Status, ImageURL) VALUES
('MENU001', 5, 'Cà phê sữa đá',      'Cà phê phin truyền thống + sữa đặc + đá',         32000, 12000, 'Available', '/img/menu/cafe-sua-da.jpg'),
('MENU002', 5, 'Cà phê đen đá',      'Cà phê phin đen nguyên chất + đá',                28000, 10000, 'Available', '/img/menu/cafe-den-da.jpg'),
('MENU003', 5, 'Cappuccino',         'Cà phê Ý với bọt sữa',                            55000, 22000, 'Available', '/img/menu/cappuccino.jpg'),
('MENU004', 5, 'Latte caramel',      'Latte với sốt caramel',                           65000, 28000, 'Available', '/img/menu/latte-caramel.jpg'),
('MENU005', 5, 'Espresso',           'Cà phê espresso nguyên chất',                     45000, 18000, 'Available', '/img/menu/espresso.jpg'),
('MENU006', 6, 'Trà đào cam sả',     'Trà đào + cam + sả tươi',                         45000, 18000, 'Available', '/img/menu/tra-dao.jpg'),
('MENU007', 6, 'Trà sữa trân châu',  'Trà sữa đen + trân châu trắng',                   50000, 22000, 'Available', '/img/menu/tra-sua-ttc.jpg'),
('MENU008', 6, 'Trà xanh mật ong',   'Trà xanh + mật ong nguyên chất',                  38000, 15000, 'Available', '/img/menu/tra-xanh.jpg'),
('MENU009', 7, 'Bánh mì thịt nướng', 'Bánh mì + thịt nướng + rau + sốt',                45000, 20000, 'Available', '/img/menu/banh-mi.jpg'),
('MENU010', 7, 'Phở bò',             'Phở bò truyền thống Hà Nội',                      75000, 35000, 'Available', '/img/menu/pho-bo.jpg'),
('MENU011', 7, 'Bún chả',            'Bún + chả nướng + nước mắm',                      80000, 38000, 'Available', '/img/menu/bun-cha.jpg'),
('MENU012', 7, 'Trứng ốp la bánh mì','Bánh mì + trứng ốp la + pate',                    35000, 15000, 'Available', '/img/menu/op-la.jpg'),
('MENU013', 8, 'Cơm gà xối mỡ',      'Cơm + gà xối mỡ + đồ chua',                       95000, 45000, 'Available', '/img/menu/com-ga.jpg'),
('MENU014', 8, 'Cơm tấm sườn',       'Cơm tấm + sườn nướng + chả + trứng',              110000, 55000, 'Available', '/img/menu/com-tam.jpg'),
('MENU015', 8, 'Mì Ý bò băm',        'Mì Ý + sốt bò băm cà chua',                       95000, 45000, 'Available', '/img/menu/mi-y.jpg'),
('MENU016', 8, 'Cá hồi áp chảo',     'Cá hồi + sốt chanh dây + rau',                    185000, 95000, 'Available', '/img/menu/ca-hoi.jpg'),
('MENU017', 3, 'Panna cotta',        'Panna cotta dâu tây',                             65000, 28000, 'Available', '/img/menu/panna-cotta.jpg'),
('MENU018', 3, 'Tiramisu',           'Tiramisu Ý truyền thống',                         75000, 32000, 'Available', '/img/menu/tiramisu.jpg'),
('MENU019', 3, 'Kem brownie',        'Brownie + kem vanilla + sốt chocolate',           70000, 30000, 'Available', '/img/menu/kem-brownie.jpg'),
('MENU020', 3, 'Chè Thái',           'Chè Thái multiple fruits',                        55000, 22000, 'Available', '/img/menu/che-thai.jpg'),
('MENU021', 4, 'Combo sinh viên',    '1 cà phê + 1 bánh mì',                            65000, 27000, 'Available', '/img/menu/combo1.jpg'),
('MENU022', 4, 'Combo gia đình',     '4 món ăn + 4 đồ uống',                            450000, 220000,'Available', '/img/menu/combo2.jpg'),
('MENU023', 4, 'Combo tình yêu',     '2 cappuccino + 1 tiramisu',                       165000, 72000, 'Available', '/img/menu/combo3.jpg'),
('MENU024', 5, 'Cold brew',          'Cà phê nguội pha 18 tiếng',                       55000, 22000, 'Available', '/img/menu/cold-brew.jpg'),
('MENU025', 5, 'Americano',          'Espresso + nước nóng',                            48000, 18000, 'Available', '/img/menu/americano.jpg'),
('MENU026', 6, 'Trà ô long sữa',     'Trà ô long + sữa tươi',                           48000, 20000, 'Available', '/img/menu/oolong.jpg'),
('MENU027', 7, 'Bánh cuốn',          'Bánh cuốn + chả lụa + nấm',                       60000, 25000, 'Available', '/img/menu/banh-cuon.jpg'),
('MENU028', 8, 'Sushi cá ngừ',       '8 miếng sushi cá ngừ đại dương',                  145000, 75000, 'Unavailable','/img/menu/sushi.jpg'),
('MENU029', 3, 'Bánh flan',          'Bánh flan caramel',                               35000, 15000, 'Available', '/img/menu/flan.jpg'),
('MENU030', 4, 'Combo trưa văn phòng','1 cơm + 1 trà + 1 tráng miệng',                  135000, 65000, 'Available', '/img/menu/combo4.jpg');

-- B5. MENU_ITEM_TAG (25 dòng - đủ 4)
INSERT INTO MENU_ITEM_TAG (ItemID, TagName) VALUES
(1, '#BestSeller'),
(1, '#Vietnamese'),
(3, '#Italian'),
(4, '#Sweet'),
(6, '#Summer'),
(7, '#Popular'),
(9, '#Breakfast'),
(10,'#Vietnamese'),
(10,'#Lunch'),
(13,'#Lunch'),
(14,'#Lunch'),
(16,'#Premium'),
(17,'#Dessert'),
(18,'#Dessert'),
(19,'#Dessert'),
(20,'#Dessert'),
(21,'#Budget'),
(22,'#Family'),
(23,'#Romantic'),
(24,'#ColdBrew'),
(25,'#Strong'),
(28,'#Japanese'),
(28,'#Unavailable'),
(30,'#Budget'),
(30,'#Lunch');

-- =====================================================================
-- PHÂN HỆ C: ĐẶT MÓN & KHUYẾN MÃI & THANH TOÁN (6 bảng)
-- =====================================================================

-- C1. CUSTOMER (10 dòng - đủ 4)
INSERT INTO CUSTOMER (CustomerName, Phone, Email, Address, LoyaltyPoints, Status) VALUES
('Công ty TNHH ABC',  '0283456789', 'abc@company.vn',  'Quận 1, TP.HCM',                  500, 'Active'),
('Anh Minh Khôi',     '0908765432', 'khoi@gmail.com',  'Quận 3, TP.HCM',                  120, 'Active'),
('Chị Lan Hương',     '0918765432', 'huong@yahoo.com', 'Quận 5, TP.HCM',                   80, 'Active'),
('Anh Quốc Bảo',      '0928765432', 'bao@email.com',   'Quận 7, TP.HCM',                  350, 'Active'),
('Chị Thu Trang',     '0938765432', 'trang@email.com', 'Bình Thạnh, TP.HCM',               45, 'Active'),
('Văn phòng XYZ',     '0283456790', 'xyz@office.vn',   'Quận 1, TP.HCM',                  700, 'Active'),
('Anh Đức Anh',       '0948765432', 'ducanh@gmail.com','Quận 4, TP.HCM',                   20, 'Active'),
('Chị Mai Phương',    '0958765432', 'phuong@gmail.com','Quận 2, TP.HCM',                  180, 'Active'),
('Anh Thành Long',    '0968765432', 'long@outlook.com','Quận 9, TP.HCM',                    0, 'Inactive'),
('Chị Hà My',         '0978765432', 'my@gmail.com',    'Thủ Đức, TP.HCM',                  90, 'Active');

-- C2. ORDER_TICKET (15 dòng - đủ 4)
INSERT INTO ORDER_TICKET (CustomerID, TableID, WaiterID, OrderDate, Status, TotalAmount, Note) VALUES
(1, 2,  3, '2026-11-13 09:30:00', 'Paid',      165000, NULL),
(2, 12, 5, '2026-11-13 10:15:00', 'Paid',      250000, NULL),
(3, 1,  3, '2026-11-13 11:00:00', 'Paid',      320000, 'Bàn ngoài sân vườn'),
(4, 16, 6, '2026-11-13 11:45:00', 'Paid',      850000, 'VIP - đặt trước'),
(5, 3,  8, '2026-11-13 12:30:00', 'Paid',      180000, NULL),
(6, 4,  3, '2026-11-13 13:00:00', 'Served',    120000, NULL),
(NULL, 11, 5, '2026-11-13 13:15:00', 'Paid',      75000, 'Khách lẻ không có thông tin'),
(7, 13, 8, '2026-11-13 14:00:00', 'Paid',      220000, NULL),
(8, 17, 6, '2026-11-13 18:30:00', 'Paid',      540000, NULL),
(NULL, 5,  12,'2026-11-13 19:00:00', 'Paid',      95000, 'Khách vãng lai'),
(10,14, 8, '2026-11-13 19:30:00', 'Served',    65000, NULL),
(1, 2,  3, '2026-11-12 09:00:00', 'Paid',      210000, NULL),
(2, 12, 5, '2026-11-12 10:30:00', 'Paid',      175000, NULL),
(4, 16, 6, '2026-11-12 12:00:00', 'Cancelled', 0,      'Khách hủy do việc đột xuất'),
(6, 1,  8, '2026-11-12 18:45:00', 'Paid',      380000, NULL);

-- C3. ORDER_LINE (35 dòng - đủ 4)
INSERT INTO ORDER_LINE (OrderID, LineNo, ItemID, Quantity, UnitPrice, Note) VALUES
(1, 1, 1,  2, 32000, NULL),
(1, 2, 21, 1, 65000, NULL),
(2, 1, 10, 1, 75000, NULL),
(2, 2, 6,  2, 45000, NULL),
(2, 3, 20, 2, 55000, NULL),
(3, 1, 3,  1, 55000, NULL),
(3, 2, 9,  3, 45000, NULL),
(3, 3, 30, 1, 135000, NULL),
(4, 1, 16, 2, 185000, 'Cá hồi chín vừa'),
(4, 2, 17, 2, 65000, NULL),
(4, 3, 22, 1, 450000, NULL),
(5, 1, 13, 1, 95000, NULL),
(5, 2, 1,  2, 32000, NULL),
(6, 1, 10, 1, 75000, NULL),
(6, 2, 12, 2, 35000, NULL),
(7, 1, 1,  2, 32000, NULL),
(7, 2, 9,  1, 45000, NULL),
(8, 1, 14, 1, 110000, NULL),
(8, 2, 7,  2, 50000, NULL),
(9, 1, 22, 1, 450000, NULL),
(9, 2, 23, 1, 165000, NULL),
(9, 3, 17, 1, 65000, NULL),
(10,1, 1,  1, 32000, NULL),
(10,2, 9,  1, 45000, NULL),
(11,1, 13, 1, 95000, NULL),
(11,2, 29, 2, 35000, NULL),
(12,1, 10, 2, 75000, NULL),
(12,2, 1,  2, 32000, NULL),
(13,1, 9,  3, 45000, NULL),
(13,2, 20, 2, 55000, NULL),
(15,1, 14, 1, 110000, NULL),
(15,2, 10, 1, 75000, NULL),
(15,3, 1,  2, 32000, NULL),
(15,4, 18, 1, 75000, NULL),
(15,5, 6,  2, 45000, NULL);

-- C4. PROMOTION (5 dòng - đủ 4)
INSERT INTO PROMOTION (PromoCode, PromoName, Description, DiscountType, DiscountValue, StartDate, EndDate, MinOrderValue, MaxDiscount, Status) VALUES
('SUMMER26',  'Summer Sale 2026',       'Giảm 15% đơn từ 200k',  'Percent', 15.00, '2026-06-01', '2026-08-31', 200000, 50000, 'Active'),
('WELCOME10', 'Welcome 10%',            'Giảm 10% cho khách mới', 'Percent', 10.00, '2026-01-01', '2026-12-31', 0,      30000, 'Active'),
('VIP50K',    'VIP giảm 50k',           'Giảm 50.000đ cho khách VIP','Fixed',  50000, '2026-01-01', '2026-12-31', 300000, NULL,  'Active'),
('LUNCH15',   'Lunch Combo 15%',        'Giảm 15% bữa trưa 11h-14h','Percent',15.00, '2026-09-01', '2026-12-31', 100000, 30000, 'Active'),
('BLACKFRI',  'Black Friday 30%',       'Giảm 30% ngày Black Friday','Percent',30.00, '2026-11-25', '2026-11-30', 0,      100000,'Active');

-- C5. APPLIES_PROMO (8 dòng - đủ 4)
INSERT INTO APPLIES_PROMO (OrderID, PromoID, DiscountAmount) VALUES
(3, 1, 48000),
(4, 1, 127500),
(9, 1, 81000),
(12,2, 21000),
(13,2, 17500),
(15,4, 57000),
(2, 5, 75000),
(8, 5, 66000);

-- C6. INVOICE (15 dòng - đủ 4)
-- InvoiceNumber có format INVyyyymmdd + sequence
INSERT INTO INVOICE (InvoiceNumber, OrderID, CashierID, InvoiceDate, SubTotal, DiscountAmount, TaxAmount, FinalAmount, PaymentMethod, PaymentStatus) VALUES
('INV20261113001', 1,  2,  '2026-11-13 09:35:00', 165000, 0,     16500, 181500, 'Cash', 'Paid'),
('INV20261113002', 2,  2,  '2026-11-13 10:20:00', 250000, 75000, 17500, 192500, 'QR',   'Paid'),
('INV20261113003', 3,  4,  '2026-11-13 11:05:00', 320000, 48000, 27200, 299200, 'Card', 'Paid'),
('INV20261113004', 4,  4,  '2026-11-13 11:50:00', 850000, 127500,72250, 794750, 'Card', 'Paid'),
('INV20261113005', 5,  2,  '2026-11-13 12:35:00', 180000, 0,     18000, 198000, 'Cash', 'Paid'),
('INV20261113007', 7,  7,  '2026-11-13 13:20:00', 75000,  0,     7500,  82500,  'Cash', 'Paid'),
('INV20261113008', 8,  7,  '2026-11-13 14:05:00', 220000, 66000, 15400, 169400, 'QR',   'Paid'),
('INV20261113009', 9,  4,  '2026-11-13 18:35:00', 540000, 81000, 45900, 504900, 'Card', 'Paid'),
('INV20261113010', 10, 7,  '2026-11-13 19:05:00', 95000,  0,     9500,  104500, 'Cash', 'Paid'),
('INV20261112001', 12, 2,  '2026-11-12 09:05:00', 210000, 21000, 18900, 207900, 'Cash', 'Paid'),
('INV20261112002', 13, 2,  '2026-11-12 10:35:00', 175000, 17500, 15750, 173250, 'Cash', 'Paid'),
('INV20261112003', 15, 4,  '2026-11-12 18:50:00', 380000, 57000, 32300, 355300, 'Card', 'Paid'),
('INV20261113006', 6,  4,  '2026-11-13 13:05:00', 120000, 0,     12000, 132000, 'Cash', 'Unpaid'),
('INV20261113011', 11, 7,  '2026-11-13 19:35:00', 65000,  0,     6500,  71500,  'Cash', 'Unpaid'),
('INV20261113004X',14, 2,  '2026-11-13 11:50:00', 0,      0,     0,     0,      'Cash', 'Refunded');

-- =====================================================================
-- PHÂN HỆ D: KHO & NHẬP HÀNG (5 bảng)
-- =====================================================================

-- D1. SUPPLIER (5 dòng - đủ 4)
INSERT INTO SUPPLIER (SupplierName, ContactName, Phone, Email, Address, Status) VALUES
('Cà phê Trung Nguyên',  'Anh Tuyên',   '0901112222', 'sales@trungnguyen.vn', 'Buôn Ma Thuột, Đắk Lắk',     'Active'),
('Nông sản Đà Lạt',      'Chị Hồng',    '0903334444', 'hong@nongsan-dl.vn',   'Đà Lạt, Lâm Đồng',           'Active'),
('Thực phẩm Sài Gòn',    'Anh Nam',     '0905556666', 'nam@tp-sg.vn',         'Quận 7, TP.HCM',             'Active'),
('Hải sản Biển Đông',    'Chị Phượng',  '0907778888', 'phuong@hs-bd.vn',      'Vũng Tàu',                   'Active'),
('Bao bì An Bình',       'Anh Khanh',   '0909990000', 'khanh@baobianbinh.vn', 'Bình Dương',                 'Inactive');

-- D2. INGREDIENT (15 dòng - đủ 4)
INSERT INTO INGREDIENT (IngredientName, Unit, StockQuantity, MinStockLevel, UnitCost, SupplierID) VALUES
('Cà phê rang',          'kg',     50.00,   10.00,   220000, 1),
('Sữa đặc',              'lon',    100.00,  30.00,   15000,  3),
('Sữa tươi',             'lít',    80.00,   20.00,   32000,  3),
('Đường',                'kg',     45.00,   10.00,   28000,  3),
('Đá viên',              'kg',     200.00,  50.00,   5000,   3),
('Trà đen',              'kg',     12.00,   5.00,    180000, 2),
('Trà xanh',             'kg',     8.00,    3.00,    220000, 2),
('Trân châu trắng',      'kg',     25.00,   10.00,   65000,  3),
('Bột cà phê Ý',         'kg',     18.00,   5.00,    280000, 1),
('Thịt bò',              'kg',     40.00,   15.00,   320000, 4),
('Thịt heo',             'kg',     35.00,   12.00,   220000, 4),
('Cá hồi',               'kg',     8.00,    5.00,    850000, 4),
('Rau xà lách',          'kg',     18.00,   5.00,    35000,  2),
('Bánh mì baguette',     'cái',    120.00,  50.00,   8000,   3),
('Trứng gà',             'quả',    200.00,  60.00,   4500,   3);

-- D3. REQUIRES_INGREDIENT (76 dòng - đủ 4)
-- Mỗi món cần những nguyên liệu gì (Bill of Materials).
-- Đây là cơ sở để ứng dụng tự trừ kho khi thu ngân xuất hoá đơn.
INSERT INTO REQUIRES_INGREDIENT (ItemID, IngredientID, QuantityRequired, Unit) VALUES
(1, 1,  0.015, 'kg'),   -- Cà phê sữa đá: 15g cà phê
(1, 2,  0.200, 'lon'),  -- + 0.2 lon sữa đặc
(1, 5,  0.150, 'kg'),   -- + 150g đá
(2, 1,  0.020, 'kg'),   -- Cà phê đen: 20g cà phê
(2, 5,  0.200, 'kg'),   -- + 200g đá
(3, 9,  0.018, 'kg'),   -- Cappuccino: 18g bột cà phê Ý
(3, 3,  0.150, 'lít'),  -- + 150ml sữa tươi
(10,10, 0.150, 'kg'),   -- Phở bò: 150g thịt bò
(10,13, 0.050, 'kg'),   -- + 50g xà lách
(13,11, 0.120, 'kg'),   -- Cơm gà: 120g thịt heo... thực ra là gà nhưng ko có nguyên liệu gà
(13,4,  0.020, 'kg'),   -- + 20g đường
(16,12, 0.200, 'kg'),   -- Cá hồi: 200g cá hồi
(16,13, 0.080, 'kg'),   -- + 80g xà lách
(9, 14, 1.000, 'cái'),  -- Bánh mì thịt: 1 bánh mì
(9, 11, 0.080, 'kg'),   -- + 80g thịt heo
(7, 6,  0.020, 'kg'),   -- Trà sữa trân châu: 20g trà đen
(7, 8,  0.050, 'kg'),   -- + 50g trân châu
(7, 3,  0.100, 'lít'),  -- + 100ml sữa tươi
(6, 7,  0.020, 'kg'),   -- Trà đào cam sả: 20g trà xanh
(6, 5,  0.200, 'kg'),   -- + 200g đá
-- Bổ sung công thức cho các món còn lại
(4, 9,  0.018, 'kg'),   -- Latte caramel: bột cà phê Ý
(4, 3,  0.200, 'lít'),  -- + sữa tươi
(4, 4,  0.010, 'kg'),   -- + đường
(5, 9,  0.018, 'kg'),   -- Espresso: bột cà phê Ý
(8, 7,  0.015, 'kg'),   -- Trà xanh mật ong: trà xanh
(8, 4,  0.010, 'kg'),   -- + đường
(8, 5,  0.200, 'kg'),   -- + đá
(11,11, 0.120, 'kg'),   -- Bún chả: thịt heo
(11,13, 0.030, 'kg'),   -- + rau xà lách
(12,15, 2.000, 'quả'),  -- Trứng ốp la bánh mì: 2 trứng
(12,14, 1.000, 'cái'),  -- + 1 bánh mì
(14,11, 0.180, 'kg'),   -- Cơm tấm sườn: thịt heo
(14,15, 1.000, 'quả'),  -- + 1 trứng
(14,13, 0.030, 'kg'),   -- + rau
(15,10, 0.120, 'kg'),   -- Mì Ý bò băm: thịt bò
(15,13, 0.020, 'kg'),   -- + rau
(17,3,  0.150, 'lít'),  -- Panna cotta: sữa tươi
(17,4,  0.020, 'kg'),   -- + đường
(18,9,  0.010, 'kg'),   -- Tiramisu: bột cà phê Ý
(18,3,  0.100, 'lít'),  -- + sữa tươi
(18,15, 1.000, 'quả'),  -- + 1 trứng
(18,4,  0.030, 'kg'),   -- + đường
(19,3,  0.100, 'lít'),  -- Kem brownie: sữa tươi
(19,4,  0.030, 'kg'),   -- + đường
(20,3,  0.100, 'lít'),  -- Chè Thái: sữa tươi
(20,4,  0.020, 'kg'),   -- + đường
(20,8,  0.030, 'kg'),   -- + trân châu
(21,1,  0.015, 'kg'),   -- Combo sinh viên: cà phê
(21,2,  0.200, 'lon'),  -- + sữa đặc
(21,14, 1.000, 'cái'),  -- + bánh mì
(22,1,  0.040, 'kg'),   -- Combo gia đình: cà phê
(22,2,  0.400, 'lon'),  -- + sữa đặc
(22,10, 0.300, 'kg'),   -- + thịt bò
(22,14, 2.000, 'cái'),  -- + 2 bánh mì
(22,5,  0.400, 'kg'),   -- + đá
(23,9,  0.036, 'kg'),   -- Combo tình yêu: bột cà phê Ý
(23,3,  0.300, 'lít'),  -- + sữa tươi
(23,4,  0.020, 'kg'),   -- + đường
(24,1,  0.025, 'kg'),   -- Cold brew: cà phê
(24,5,  0.200, 'kg'),   -- + đá
(25,1,  0.020, 'kg'),   -- Americano: cà phê
(25,5,  0.200, 'kg'),   -- + đá
(26,7,  0.020, 'kg'),   -- Trà đào long nhãn: trà xanh
(26,5,  0.200, 'kg'),   -- + đá
(26,8,  0.030, 'kg'),   -- + trân châu
(27,11, 0.100, 'kg'),   -- Bánh cuốn: thịt heo
(27,13, 0.020, 'kg'),   -- + rau
(28,12, 0.150, 'kg'),   -- Sushi cá ngừ: cá hồi
(28,13, 0.020, 'kg'),   -- + rau
(29,15, 1.000, 'quả'),  -- Bánh flan: 1 trứng
(29,3,  0.100, 'lít'),  -- + sữa tươi
(29,4,  0.020, 'kg'),   -- + đường
(30,1,  0.015, 'kg'),   -- Combo trưa văn phòng: cà phê
(30,2,  0.200, 'lon'),  -- + sữa đặc
(30,11, 0.120, 'kg'),   -- + thịt heo
(30,5,  0.150, 'kg');   -- + đá

-- D4. PURCHASE_ORDER (8 dòng - đủ 4)
INSERT INTO PURCHASE_ORDER (POCode, SupplierID, CreatedBy, OrderDate, ExpectedDate, ReceivedDate, Status, TotalAmount, Note) VALUES
('PO2026-001', 1, 1, '2026-10-15 09:00:00', '2026-10-18', '2026-10-17 14:00:00', 'Received',  12000000, 'Hàng cà phê tháng 10'),
('PO2026-002', 3, 1, '2026-10-20 10:30:00', '2026-10-22', '2026-10-22 09:00:00', 'Received',  4500000,  'Sữa + đường + đá'),
('PO2026-003', 4, 9, '2026-10-25 14:00:00', '2026-10-27', '2026-10-27 16:00:00', 'Received',  28000000, 'Hải sản + thịt'),
('PO2026-004', 2, 1, '2026-11-01 08:00:00', '2026-11-03', '2026-11-03 10:00:00', 'Received',  3200000,  'Rau Đà Lạt'),
('PO2026-005', 1, 1, '2026-11-10 11:00:00', '2026-11-13', NULL,                  'Approved',  15000000, 'Hàng cà phê tháng 11'),
('PO2026-006', 3, 9, '2026-11-12 09:30:00', '2026-11-14', NULL,                  'Pending',   5000000,  'Sữa + trân châu'),
('PO2026-007', 4, 9, '2026-11-13 15:00:00', '2026-11-15', NULL,                  'Pending',   12000000, 'Cá hồi + thịt bò'),
('PO2026-008', 5, 1, '2026-09-01 09:00:00', NULL,         NULL,                  'Cancelled', 0,        'Đã hủy - đổi nhà cung cấp');

-- D5. CONTAINS_INGREDIENT (15 dòng - đủ 4)
INSERT INTO CONTAINS_INGREDIENT (POID, IngredientID, QuantityOrdered, UnitCost) VALUES
(1, 1, 50.00,  220000),  -- PO001: 50kg cà phê
(2, 2, 100.00, 15000),   -- PO002: 100 lon sữa đặc
(2, 3, 80.00,  32000),   -- + 80 lít sữa tươi
(2, 4, 45.00,  28000),   -- + 45kg đường
(2, 5, 200.00, 5000),    -- + 200kg đá
(3, 10,40.00, 320000),   -- PO003: 40kg thịt bò
(3, 12,8.00,  850000),   -- + 8kg cá hồi
(3, 11,35.00, 220000),   -- + 35kg thịt heo
(4, 13,18.00, 35000),    -- PO004: 18kg xà lách
(4, 14,120.00,8000),     -- + 120 bánh mì
(4, 15,200.00,4500),     -- + 200 quả trứng
(5, 1, 60.00,  220000),  -- PO005: 60kg cà phê
(5, 9, 18.00,  280000),  -- + 18kg bột cà phê Ý
(6, 2, 80.00,  15000),   -- PO006: 80 lon sữa đặc
(6, 8, 25.00,  65000);   -- + 25kg trân châu

SET FOREIGN_KEY_CHECKS = 1;
COMMIT;

-- =====================================================================
-- Kiểm tra số dòng đã insert
-- =====================================================================
-- Lưu ý: 'Rows' là từ khoá dành riêng trong MySQL 8 → dùng alias RowCount
SELECT 'EMPLOYEE'         AS TableName, COUNT(*) AS RowCount FROM EMPLOYEE
UNION ALL SELECT 'EMPLOYEE_PHONE',    COUNT(*) FROM EMPLOYEE_PHONE
UNION ALL SELECT 'USER_ACCOUNT',     COUNT(*) FROM USER_ACCOUNT
UNION ALL SELECT 'MANAGER',          COUNT(*) FROM MANAGER
UNION ALL SELECT 'CASHIER',          COUNT(*) FROM CASHIER
UNION ALL SELECT 'WAITER',           COUNT(*) FROM WAITER
UNION ALL SELECT 'KITCHEN',          COUNT(*) FROM KITCHEN
UNION ALL SELECT 'WORK_SHIFT',       COUNT(*) FROM WORK_SHIFT
UNION ALL SELECT 'WORKS_IN',         COUNT(*) FROM WORKS_IN
UNION ALL SELECT 'ZONE',             COUNT(*) FROM ZONE
UNION ALL SELECT 'DINING_TABLE',     COUNT(*) FROM DINING_TABLE
UNION ALL SELECT 'CATEGORY',         COUNT(*) FROM CATEGORY
UNION ALL SELECT 'MENU_ITEM',        COUNT(*) FROM MENU_ITEM
UNION ALL SELECT 'MENU_ITEM_TAG',    COUNT(*) FROM MENU_ITEM_TAG
UNION ALL SELECT 'CUSTOMER',         COUNT(*) FROM CUSTOMER
UNION ALL SELECT 'ORDER_TICKET',     COUNT(*) FROM ORDER_TICKET
UNION ALL SELECT 'ORDER_LINE',       COUNT(*) FROM ORDER_LINE
UNION ALL SELECT 'PROMOTION',        COUNT(*) FROM PROMOTION
UNION ALL SELECT 'APPLIES_PROMO',    COUNT(*) FROM APPLIES_PROMO
UNION ALL SELECT 'INVOICE',          COUNT(*) FROM INVOICE
UNION ALL SELECT 'SUPPLIER',         COUNT(*) FROM SUPPLIER
UNION ALL SELECT 'INGREDIENT',       COUNT(*) FROM INGREDIENT
UNION ALL SELECT 'REQUIRES_INGREDIENT',COUNT(*) FROM REQUIRES_INGREDIENT
UNION ALL SELECT 'PURCHASE_ORDER',   COUNT(*) FROM PURCHASE_ORDER
UNION ALL SELECT 'CONTAINS_INGREDIENT',COUNT(*) FROM CONTAINS_INGREDIENT;
