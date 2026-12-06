-- =====================================================================
-- 11_upgrade_members_owner_bar.sql
-- Nâng cấp Bistro 03 lần 2:
--   1. Vai trò OWNER (chủ doanh nghiệp) — quyền cao nhất
--   2. Hội viên: hạng thành viên + chi tiêu + ngày sinh
--   3. Trạm chế biến: MENU_ITEM.Station = 'Kitchen' | 'Bar'
--      (bếp không nhận đồ uống, pha chế không nhận món ăn)
--   4. Thêm món "Bún riêu" + nguyên liệu + công thức
--   5. Tài khoản chủ doanh nghiệp và tài khoản pha chế (quầy bar)
--   6. Chỉ mục tra cứu hội viên theo số điện thoại
--
-- Script chạy lại nhiều lần không lỗi (idempotent).
-- Chạy SAU 10_upgrade_features.sql:
--   mysql -u root -p restaurant_cafe_db < 11_upgrade_members_owner_bar.sql
-- =====================================================================
USE restaurant_cafe_db;
-- Bắt buộc: script chứa tiếng Việt (tên hạng, tên nguyên liệu, tên danh mục).
-- Nếu client đang ở charset latin1/cp850 thì các chuỗi này bị lưu sai (mojibake)
-- và mọi câu UPDATE ... WHERE CategoryName = 'Đồ uống' sẽ không khớp dòng nào.
SET NAMES utf8mb4;

-- ---------------------------------------------------------------------
-- 0. Helper: thêm cột nếu chưa có
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_add_column_if_missing;
DELIMITER $$
CREATE PROCEDURE sp_add_column_if_missing(IN p_table VARCHAR(64), IN p_column VARCHAR(64), IN p_definition TEXT)
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.COLUMNS
     WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = p_table AND COLUMN_NAME = p_column
  ) THEN
    SET @ddl = CONCAT('ALTER TABLE `', p_table, '` ADD COLUMN `', p_column, '` ', p_definition);
    PREPARE stmt FROM @ddl;
    EXECUTE stmt;
    DEALLOCATE PREPARE stmt;
  END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- 1. Vai trò chủ doanh nghiệp
-- ---------------------------------------------------------------------
ALTER TABLE USER_ACCOUNT
  MODIFY Role ENUM('Manager','Cashier','Waiter','Kitchen','Admin','Owner')
  NOT NULL DEFAULT 'Cashier';

-- ---------------------------------------------------------------------
-- 2. Hạng thành viên (cấu hình được mức chi tiêu -> ưu đãi)
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS MEMBER_TIER (
    TierCode        VARCHAR(20)   PRIMARY KEY,
    TierName        VARCHAR(50)   NOT NULL,
    MinSpend        DECIMAL(12,2) NOT NULL DEFAULT 0,
    DiscountPercent DECIMAL(5,2)  NOT NULL DEFAULT 0,
    PointsPer10000  INT           NOT NULL DEFAULT 1,
    Perks           VARCHAR(255)  NULL,
    SortOrder       INT           NOT NULL DEFAULT 0,
    CONSTRAINT CHK_TIER_Discount CHECK (DiscountPercent >= 0 AND DiscountPercent <= 50),
    CONSTRAINT CHK_TIER_MinSpend CHECK (MinSpend >= 0)
) ENGINE=InnoDB;

INSERT INTO MEMBER_TIER (TierCode, TierName, MinSpend, DiscountPercent, PointsPer10000, Perks, SortOrder) VALUES
('BRONZE',   'Đồng',      0,        0.00, 1, 'Tích 1 điểm cho mỗi 10.000 ₫ · Nhận tin ưu đãi hằng tháng', 1),
('SILVER',   'Bạc',       500000,   3.00, 1, 'Giảm 3% mọi hoá đơn · Ưu tiên giữ bàn cuối tuần', 2),
('GOLD',     'Vàng',      2000000,  5.00, 2, 'Giảm 5% mọi hoá đơn · Quà sinh nhật 100.000 ₫ · Ưu tiên bàn VIP', 3),
('PLATINUM', 'Kim cương', 5000000,  8.00, 3, 'Giảm 8% mọi hoá đơn · Quà sinh nhật 200.000 ₫ · Miễn phí nâng hạng bàn', 4)
ON DUPLICATE KEY UPDATE
  TierName = VALUES(TierName),
  MinSpend = VALUES(MinSpend),
  DiscountPercent = VALUES(DiscountPercent),
  PointsPer10000 = VALUES(PointsPer10000),
  Perks = VALUES(Perks),
  SortOrder = VALUES(SortOrder);

-- ---------------------------------------------------------------------
-- 3. Hội viên: ngày sinh, tổng chi tiêu, hạng
-- ---------------------------------------------------------------------
CALL sp_add_column_if_missing('CUSTOMER', 'Birthday',   'DATE NULL AFTER Phone');
CALL sp_add_column_if_missing('CUSTOMER', 'TotalSpent', 'DECIMAL(12,2) NOT NULL DEFAULT 0 AFTER LoyaltyPoints');
CALL sp_add_column_if_missing('CUSTOMER', 'TierCode',   "VARCHAR(20) NOT NULL DEFAULT 'BRONZE' AFTER TotalSpent");
CALL sp_add_column_if_missing('CUSTOMER', 'MemberNote', 'VARCHAR(255) NULL AFTER TierCode');

-- Khoá ngoại hạng thành viên (bỏ qua nếu đã có)
SET @has_fk := (
  SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS
   WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'CUSTOMER'
     AND CONSTRAINT_NAME = 'FK_CUS_Tier'
);
SET @sql := IF(@has_fk = 0,
  'ALTER TABLE CUSTOMER ADD CONSTRAINT FK_CUS_Tier FOREIGN KEY (TierCode) REFERENCES MEMBER_TIER(TierCode) ON DELETE RESTRICT ON UPDATE CASCADE',
  'SELECT 1');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- Chỉ mục tra cứu nhanh theo số điện thoại (thu ngân gõ số là ra hội viên)
SET @has_idx := (
  SELECT COUNT(*) FROM information_schema.STATISTICS
   WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'CUSTOMER' AND INDEX_NAME = 'IDX_CUS_Phone'
);
SET @sql := IF(@has_idx = 0,
  'CREATE INDEX IDX_CUS_Phone ON CUSTOMER(Phone)',
  'SELECT 1');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- Đồng bộ hạng cho dữ liệu cũ (dựa trên tổng chi tiêu đã ghi nhận)
UPDATE CUSTOMER c
   SET c.TierCode = COALESCE((
         SELECT t.TierCode FROM MEMBER_TIER t
          WHERE t.MinSpend <= c.TotalSpent
          ORDER BY t.MinSpend DESC LIMIT 1
       ), 'BRONZE')
 WHERE c.TierCode IS NULL OR c.TierCode = 'BRONZE';

-- ---------------------------------------------------------------------
-- 4. Trạm chế biến của từng món: Kitchen (bếp) / Bar (pha chế)
-- ---------------------------------------------------------------------
CALL sp_add_column_if_missing('MENU_ITEM', 'Station', "ENUM('Kitchen','Bar') NOT NULL DEFAULT 'Kitchen' AFTER Status");
DROP PROCEDURE IF EXISTS sp_add_column_if_missing;

-- Đồ uống (Đồ uống, Cà phê, Trà) -> quầy pha chế; còn lại -> bếp
UPDATE MENU_ITEM mi
  JOIN CATEGORY c ON c.CategoryID = mi.CategoryID
   SET mi.Station = 'Bar'
 WHERE c.CategoryName IN ('Đồ uống', 'Cà phê', 'Trà')
    OR c.ParentCategoryID IN (
         SELECT x.CategoryID FROM (SELECT CategoryID FROM CATEGORY
                                    WHERE CategoryName IN ('Đồ uống', 'Cà phê', 'Trà')) x
       );

-- ---------------------------------------------------------------------
-- 5. Món mới: Bún riêu + nguyên liệu + công thức
-- ---------------------------------------------------------------------
INSERT INTO CATEGORY (CategoryName, ParentCategoryID, Description, SortOrder)
SELECT 'Món nước', c.CategoryID, 'Các món nước: bún, phở, miến', 3
  FROM CATEGORY c
 WHERE c.CategoryName = 'Đồ ăn'
   AND NOT EXISTS (SELECT 1 FROM CATEGORY x WHERE x.CategoryName = 'Món nước');

INSERT INTO INGREDIENT (IngredientName, Unit, StockQuantity, MinStockLevel, UnitCost, SupplierID, Category, MaxStockLevel)
SELECT 'Bún tươi', 'kg', 12, 4, 22000, NULL, 'Nguyên liệu đồ ăn', 40
 WHERE NOT EXISTS (SELECT 1 FROM INGREDIENT WHERE IngredientName = 'Bún tươi');
INSERT INTO INGREDIENT (IngredientName, Unit, StockQuantity, MinStockLevel, UnitCost, SupplierID, Category, MaxStockLevel)
SELECT 'Cua đồng', 'kg', 5, 2, 120000, NULL, 'Nguyên liệu đồ ăn', 20
 WHERE NOT EXISTS (SELECT 1 FROM INGREDIENT WHERE IngredientName = 'Cua đồng');
INSERT INTO INGREDIENT (IngredientName, Unit, StockQuantity, MinStockLevel, UnitCost, SupplierID, Category, MaxStockLevel)
SELECT 'Cà chua', 'kg', 8, 3, 25000, NULL, 'Nguyên liệu đồ ăn', 30
 WHERE NOT EXISTS (SELECT 1 FROM INGREDIENT WHERE IngredientName = 'Cà chua');
INSERT INTO INGREDIENT (IngredientName, Unit, StockQuantity, MinStockLevel, UnitCost, SupplierID, Category, MaxStockLevel)
SELECT 'Đậu hũ', 'kg', 4, 2, 30000, NULL, 'Nguyên liệu đồ ăn', 20
 WHERE NOT EXISTS (SELECT 1 FROM INGREDIENT WHERE IngredientName = 'Đậu hũ');
INSERT INTO INGREDIENT (IngredientName, Unit, StockQuantity, MinStockLevel, UnitCost, SupplierID, Category, MaxStockLevel)
SELECT 'Mắm tôm', 'kg', 2, 1, 90000, NULL, 'Gia vị & phụ liệu', 10
 WHERE NOT EXISTS (SELECT 1 FROM INGREDIENT WHERE IngredientName = 'Mắm tôm');
INSERT INTO INGREDIENT (IngredientName, Unit, StockQuantity, MinStockLevel, UnitCost, SupplierID, Category, MaxStockLevel)
SELECT 'Rau sống', 'kg', 6, 2, 20000, NULL, 'Nguyên liệu đồ ăn', 25
 WHERE NOT EXISTS (SELECT 1 FROM INGREDIENT WHERE IngredientName = 'Rau sống');

-- Món "Bún riêu": ItemCode để trigger sinh (MENU031...)
INSERT INTO MENU_ITEM (ItemCode, CategoryID, ItemName, Description, Note, Price, Cost, Status, Station, ImageURL)
SELECT NULL, c.CategoryID, 'Bún riêu',
       'Bún riêu cua đồng, cà chua, đậu hũ, mắm tôm, rau sống',
       'Món nước đặc sản — thuộc bếp nóng', 65000, 27000, 'Available', 'Kitchen', '/img/menu/bun-rieu.jpg'
  FROM CATEGORY c
 WHERE c.CategoryName = 'Món nước'
   AND NOT EXISTS (SELECT 1 FROM MENU_ITEM m WHERE m.ItemName = 'Bún riêu');

-- Công thức (BOM) cho Bún riêu
INSERT INTO REQUIRES_INGREDIENT (ItemID, IngredientID, QuantityRequired, Unit)
SELECT m.ItemID, i.IngredientID, q.qty, i.Unit
  FROM MENU_ITEM m
  JOIN INGREDIENT i ON i.IngredientName IN ('Bún tươi','Cua đồng','Cà chua','Đậu hũ','Mắm tôm','Rau sống')
  JOIN (
        SELECT 'Bún tươi' AS name, 0.180 AS qty UNION ALL
        SELECT 'Cua đồng', 0.120 UNION ALL
        SELECT 'Cà chua', 0.080 UNION ALL
        SELECT 'Đậu hũ', 0.050 UNION ALL
        SELECT 'Mắm tôm', 0.010 UNION ALL
        SELECT 'Rau sống', 0.060
       ) q ON q.name = i.IngredientName
 WHERE m.ItemName = 'Bún riêu'
   AND NOT EXISTS (
     SELECT 1 FROM REQUIRES_INGREDIENT r
      WHERE r.ItemID = m.ItemID AND r.IngredientID = i.IngredientID
   );

INSERT IGNORE INTO MENU_ITEM_TAG (ItemID, TagName)
SELECT ItemID, 'Đặc sản' FROM MENU_ITEM WHERE ItemName = 'Bún riêu';

-- ---------------------------------------------------------------------
-- 6. Tài khoản chủ doanh nghiệp + tài khoản pha chế (quầy bar)
--    Mật khẩu chung: Bistro@2026 (SHA-256)
-- ---------------------------------------------------------------------
-- 6.1 Chủ doanh nghiệp
INSERT INTO EMPLOYEE (EmployeeCode, FullName, Gender, DateOfBirth, Salary, HireDate, Status, SupervisorID)
SELECT NULL, 'Chủ doanh nghiệp Bistro 03', 'Other', '1985-01-01', 40000000, CURDATE(), 'Active', NULL
 WHERE NOT EXISTS (
   SELECT 1 FROM USER_ACCOUNT u WHERE u.Username = 'owner_bistro'
 );

INSERT INTO MANAGER (EmployeeID, BonusRate, Department)
SELECT e.EmployeeID, 10.00, 'Ban giám đốc'
  FROM EMPLOYEE e
 WHERE e.FullName = 'Chủ doanh nghiệp Bistro 03'
   AND NOT EXISTS (SELECT 1 FROM MANAGER m WHERE m.EmployeeID = e.EmployeeID);

INSERT INTO USER_ACCOUNT (EmployeeID, Username, PasswordHash, Role, IsActive)
SELECT e.EmployeeID, 'owner_bistro', '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263', 'Owner', 1
  FROM EMPLOYEE e
 WHERE e.FullName = 'Chủ doanh nghiệp Bistro 03'
   AND NOT EXISTS (SELECT 1 FROM USER_ACCOUNT u WHERE u.Username = 'owner_bistro');

-- 6.2 Nhân viên pha chế (thuộc KITCHEN, trạm "Quầy bar")
INSERT INTO EMPLOYEE (EmployeeCode, FullName, Gender, DateOfBirth, Salary, HireDate, Status, SupervisorID)
SELECT NULL, 'Nguyễn Hoàng Nam', 'Male', '2000-05-20', 9000000, CURDATE(), 'Active', NULL
 WHERE NOT EXISTS (SELECT 1 FROM USER_ACCOUNT u WHERE u.Username = 'bar_nam');

INSERT INTO KITCHEN (EmployeeID, KitchenStation, Shift)
SELECT e.EmployeeID, 'Quầy bar', 'Evening'
  FROM EMPLOYEE e
 WHERE e.FullName = 'Nguyễn Hoàng Nam'
   AND NOT EXISTS (SELECT 1 FROM KITCHEN k WHERE k.EmployeeID = e.EmployeeID);

INSERT INTO USER_ACCOUNT (EmployeeID, Username, PasswordHash, Role, IsActive)
SELECT e.EmployeeID, 'bar_nam', '770f8be37e63dfa207d7ae01218b745ba424a4a741b9d7cdf9433529ce86c263', 'Kitchen', 1
  FROM EMPLOYEE e
 WHERE e.FullName = 'Nguyễn Hoàng Nam'
   AND NOT EXISTS (SELECT 1 FROM USER_ACCOUNT u WHERE u.Username = 'bar_nam');

-- 6.3 Hồ sơ nhân sự bếp hiện có: đặt trạm "Bếp nóng" nếu đang trống
UPDATE KITCHEN SET KitchenStation = 'Bếp nóng'
 WHERE KitchenStation IS NULL OR TRIM(KitchenStation) = '';

-- 6.3b Tự sửa tên bị lỗi charset (mojibake) nếu lần chạy trước dùng sai bảng mã.
--      Chỉ sửa khi giá trị hiện tại thực sự chứa ký tự rác, không ghi đè tên đã sửa tay.
UPDATE EMPLOYEE e
  JOIN USER_ACCOUNT u ON u.EmployeeID = e.EmployeeID
   SET e.FullName = 'Chủ doanh nghiệp Bistro 03'
 WHERE u.Username = 'owner_bistro'
   AND (e.FullName LIKE '%├%' OR e.FullName LIKE '%ß%' OR e.FullName LIKE '%─%' OR e.FullName LIKE '%ð%');

UPDATE EMPLOYEE e
  JOIN USER_ACCOUNT u ON u.EmployeeID = e.EmployeeID
   SET e.FullName = 'Nguyễn Hoàng Nam'
 WHERE u.Username = 'bar_nam'
   AND (e.FullName LIKE '%├%' OR e.FullName LIKE '%ß%' OR e.FullName LIKE '%─%' OR e.FullName LIKE '%ð%');

UPDATE MANAGER m
  JOIN EMPLOYEE e ON e.EmployeeID = m.EmployeeID
  JOIN USER_ACCOUNT u ON u.EmployeeID = e.EmployeeID
   SET m.Department = 'Ban giám đốc'
 WHERE u.Username = 'owner_bistro'
   AND (m.Department LIKE '%├%' OR m.Department LIKE '%ß%' OR m.Department LIKE '%─%' OR m.Department LIKE '%ð%');

UPDATE KITCHEN k
  JOIN EMPLOYEE e ON e.EmployeeID = k.EmployeeID
  JOIN USER_ACCOUNT u ON u.EmployeeID = e.EmployeeID
   SET k.KitchenStation = 'Quầy bar'
 WHERE u.Username = 'bar_nam'
   AND (k.KitchenStation LIKE '%├%' OR k.KitchenStation LIKE '%ß%' OR k.KitchenStation LIKE '%─%' OR k.KitchenStation LIKE '%ð%');

-- ---------------------------------------------------------------------
-- 6.4 Đồng bộ tổng chi tiêu từ hoá đơn đã thu (chạy lại vẫn đúng)
-- ---------------------------------------------------------------------
UPDATE CUSTOMER c
  LEFT JOIN (
    SELECT o.CustomerID, SUM(i.FinalAmount) AS Spent
      FROM INVOICE i
      JOIN ORDER_TICKET o ON o.OrderID = i.OrderID
     WHERE i.PaymentStatus = 'Paid' AND o.CustomerID IS NOT NULL
     GROUP BY o.CustomerID
  ) s ON s.CustomerID = c.CustomerID
   SET c.TotalSpent = GREATEST(c.TotalSpent, COALESCE(s.Spent, 0));

UPDATE CUSTOMER c
   SET c.TierCode = COALESCE((
         SELECT t.TierCode FROM MEMBER_TIER t
          WHERE t.MinSpend <= c.TotalSpent
          ORDER BY t.MinSpend DESC LIMIT 1
       ), 'BRONZE'),
       c.LoyaltyPoints = GREATEST(c.LoyaltyPoints, FLOOR(c.TotalSpent / 10000));

-- ---------------------------------------------------------------------
-- 7. Kiểm tra nhanh
-- ---------------------------------------------------------------------
SELECT 'MEMBER_TIER' AS Bang, COUNT(*) AS SoDong FROM MEMBER_TIER
UNION ALL SELECT 'CUSTOMER', COUNT(*) FROM CUSTOMER
UNION ALL SELECT 'MENU_ITEM (Bar)', COUNT(*) FROM MENU_ITEM WHERE Station = 'Bar'
UNION ALL SELECT 'MENU_ITEM (Kitchen)', COUNT(*) FROM MENU_ITEM WHERE Station = 'Kitchen'
UNION ALL SELECT 'USER_ACCOUNT (Owner)', COUNT(*) FROM USER_ACCOUNT WHERE Role = 'Owner';
