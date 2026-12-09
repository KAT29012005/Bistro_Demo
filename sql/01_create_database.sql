-- =====================================================================
-- 01_create_database.sql
-- BÀI TẬP LỚN 2 - HỆ CƠ SỞ DỮ LIỆU (CO2013) - HK261
-- NHÓM 03: Tuấn (2353272) – Trưởng nhóm, Hiếu (2352325)
-- GV: ThS. Nguyễn Minh Tâm
--
-- PHẦN 1.1: TẠO BẢNG (DDL) — ĐÁP ỨNG YÊU CẦU 4.1 (2 điểm)
--   ✓ Khóa chính tự tăng (AUTO_INCREMENT)        — EMPLOYEE, USER_ACCOUNT, WORK_SHIFT, ...
--   ✓ Khóa chính có tiền tố + tự tăng (EMP001)    — sinhbởi trigger trg_employee_before_insert
--   ✓ Ràng buộc FOREIGN KEY                       — toàn bộ bảng con
--   ✓ UNIQUE / NOT NULL / DEFAULT                 — mọi bảng
--   ✓ CHECK trên 1 cột (Price > 0)                — CHK_MI_Price_Positive
--   ✓ CHECK trên 2 cột (StartTime < EndTime)      — CHK_WKS_Time_Order, CHK_PRM_Date_Order, CHK_PO_Dates
--
-- Tổng cộng 25 bảng chia làm 4 phân hệ:
--   A. Nhân sự & Tài khoản & Ca làm việc (9 bảng)
--   B. Không gian quán & Thực đơn (5 bảng)
--   C. Đặt món & Khuyến mãi & Thanh toán (6 bảng)
--   D. Kho & Nhập hàng (5 bảng)
-- =====================================================================

-- Bắt buộc: script chứa tiếng Việt — đọc/ghi bằng utf8mb4 để không bị lỗi chữ
SET NAMES utf8mb4;

DROP DATABASE IF EXISTS restaurant_cafe_db;
CREATE DATABASE restaurant_cafe_db
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;
USE restaurant_cafe_db;

SET FOREIGN_KEY_CHECKS = 0;

-- =====================================================================
-- PHÂN HỆ A: NHÂN SỰ & TÀI KHOẢN & CA LÀM VIỆC (8 bảng)
-- =====================================================================

-- A1. EMPLOYEE - Bảng thực thể mạnh gốc của phân hệ nhân sự
-- Sử dụng AUTO_INCREMENT (khóa chính tự tăng - YÊU CẦU 4.1)
CREATE TABLE EMPLOYEE (
    EmployeeID       INT AUTO_INCREMENT PRIMARY KEY,
    EmployeeCode     VARCHAR(10)  NOT NULL UNIQUE,           -- PK có tiền tố EMP001 (sinh bởi trigger)
    FullName         VARCHAR(100) NOT NULL,
    Gender           ENUM('Male','Female','Other') NOT NULL,
    DateOfBirth      DATE         NULL,
    Salary           DECIMAL(12,2) NOT NULL,
    HireDate         DATE         NOT NULL DEFAULT (CURRENT_DATE),
    Status           ENUM('Active','Inactive','OnLeave') NOT NULL DEFAULT 'Active',
    SupervisorID     INT          NULL,                       -- Đệ quy FK (SET NULL khi xóa sếp)
    CreatedAt        TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UpdatedAt        TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    -- CHECK ràng buộc nghiệp vụ
    CONSTRAINT CHK_EMP_Salary_Positive    CHECK (Salary > 0),
    CONSTRAINT CHK_EMP_Salary_Range       CHECK (Salary <= 50000000),
    -- Lưu ý: MySQL 8.0.16+ KHÔNG cho dùng hàm không tất định (CURRENT_DATE/NOW())
    -- trong CHECK constraint (lỗi 3814). Dùng biên ngày cố định; quy tắc
    -- "ngày vào làm không được ở tương lai" được kiểm bằng trigger.
    CONSTRAINT CHK_EMP_HireDate_Valid     CHECK (HireDate >= '1950-01-01' AND HireDate <= '2100-12-31'),
    -- Bỏ CHECK (SupervisorID <> EmployeeID): MySQL 8 trả lỗi 3823 vì cột này
    -- thuộc FK ON DELETE SET NULL. Quy tắc "không tự làm sếp chính mình"
    -- được kiểm soát ở tầng trigger nghiệp vụ.
    -- Khóa ngoại đệ quy
    CONSTRAINT FK_EMP_Supervisor
        FOREIGN KEY (SupervisorID) REFERENCES EMPLOYEE(EmployeeID)
        ON DELETE SET NULL ON UPDATE CASCADE
) ENGINE=InnoDB;

-- A2. EMPLOYEE_PHONE - Thuộc tính đa trị (số điện thoại)
-- PK kép (EmployeeID, PhoneType) - ánh xạ thuộc tính đa trị Phone từ EERD
CREATE TABLE EMPLOYEE_PHONE (
    EmployeeID   INT          NOT NULL,
    PhoneType    ENUM('Mobile','Home','Work') NOT NULL DEFAULT 'Mobile',
    PhoneNumber  VARCHAR(15)  NOT NULL,
    IsPrimary    TINYINT(1)   NOT NULL DEFAULT 0,
    PRIMARY KEY (EmployeeID, PhoneType),
    CONSTRAINT FK_EPH_Employee
        FOREIGN KEY (EmployeeID) REFERENCES EMPLOYEE(EmployeeID)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT CHK_EPH_Primary_Flag CHECK (IsPrimary IN (0,1))
) ENGINE=InnoDB;

-- A3. USER_ACCOUNT - Tài khoản đăng nhập hệ thống
-- UNIQUE(EmployeeID) vì quan hệ 1:1 HAS_ACCOUNT
CREATE TABLE USER_ACCOUNT (
    AccountID     INT AUTO_INCREMENT PRIMARY KEY,
    EmployeeID    INT          NOT NULL UNIQUE,
    Username      VARCHAR(50)  NOT NULL UNIQUE,
    PasswordHash  VARCHAR(255) NOT NULL,
    -- Kitchen: tài khoản bếp — nhận đơn và xác nhận tình trạng món
    Role          ENUM('Manager','Cashier','Waiter','Kitchen','Admin') NOT NULL DEFAULT 'Cashier',
    IsActive      TINYINT(1)   NOT NULL DEFAULT 1,
    LastLogin     TIMESTAMP    NULL,
    CreatedAt     TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT FK_UAC_Employee
        FOREIGN KEY (EmployeeID) REFERENCES EMPLOYEE(EmployeeID)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT CHK_UAC_Username_Length CHECK (CHAR_LENGTH(Username) >= 4),
    CONSTRAINT CHK_UAC_Active_Flag      CHECK (IsActive IN (0,1))
) ENGINE=InnoDB;

-- A4. MANAGER - Subtype của EMPLOYEE (Specialization total+disjoint)
-- PK = FK EmployeeID (kế thừa), quan hệ 1:1 với EMPLOYEE
CREATE TABLE MANAGER (
    EmployeeID    INT          PRIMARY KEY,
    BonusRate     DECIMAL(5,2) NOT NULL DEFAULT 0.00,
    Department    VARCHAR(50)  NOT NULL,
    ManagedSince  DATE         NOT NULL DEFAULT (CURRENT_DATE),
    CONSTRAINT FK_MGR_Employee
        FOREIGN KEY (EmployeeID) REFERENCES EMPLOYEE(EmployeeID)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT CHK_MGR_Bonus_Range CHECK (BonusRate >= 0 AND BonusRate <= 50)
) ENGINE=InnoDB;

-- A5. CASHIER - Subtype của EMPLOYEE
CREATE TABLE CASHIER (
    EmployeeID   INT          PRIMARY KEY,
    CashierCode  VARCHAR(10)  NOT NULL UNIQUE,
    Shift        ENUM('Morning','Afternoon','Evening') NOT NULL DEFAULT 'Morning',
    CONSTRAINT FK_CSH_Employee
        FOREIGN KEY (EmployeeID) REFERENCES EMPLOYEE(EmployeeID)
        ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB;

-- A6. WAITER - Subtype của EMPLOYEE
CREATE TABLE WAITER (
    EmployeeID    INT          PRIMARY KEY,
    ServiceArea   VARCHAR(50)  NOT NULL,
    HourlyRate    DECIMAL(10,2) NOT NULL,
    CONSTRAINT FK_WTR_Employee
        FOREIGN KEY (EmployeeID) REFERENCES EMPLOYEE(EmployeeID)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT CHK_WTR_HourlyRate CHECK (HourlyRate > 0)
) ENGINE=InnoDB;

-- A7. KITCHEN - Subtype của EMPLOYEE cho nhân viên bếp
-- Một tài khoản bếp chỉ nhận đơn và chuyển trạng thái món (Pending -> Cooking -> Ready)
CREATE TABLE KITCHEN (
    EmployeeID      INT          PRIMARY KEY,
    KitchenStation  VARCHAR(50)  NOT NULL,                    -- Bếp nóng / Bếp lạnh / Bar
    Shift           ENUM('Morning','Afternoon','Evening') NOT NULL DEFAULT 'Morning',
    CONSTRAINT FK_KIT_Employee
        FOREIGN KEY (EmployeeID) REFERENCES EMPLOYEE(EmployeeID)
        ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB;

-- A8. WORK_SHIFT - Ca làm việc của nhân viên
-- CHECK trên 2 cột (StartTime < EndTime) - YÊU CẦU 4.1
CREATE TABLE WORK_SHIFT (
    ShiftID       INT AUTO_INCREMENT PRIMARY KEY,
    EmployeeID    INT          NOT NULL,
    ShiftDate     DATE         NOT NULL,
    StartTime     TIME         NOT NULL,
    EndTime       TIME         NOT NULL,
    HoursWorked   DECIMAL(4,2) GENERATED ALWAYS AS (TIMESTAMPDIFF(MINUTE, StartTime, EndTime) / 60.0) STORED,
    Note          VARCHAR(255) NULL,
    CONSTRAINT FK_WKS_Employee
        FOREIGN KEY (EmployeeID) REFERENCES EMPLOYEE(EmployeeID)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    -- CHECK trên 2 cột: thời gian bắt đầu ca phải trước thời gian kết thúc
    CONSTRAINT CHK_WKS_Time_Order CHECK (StartTime < EndTime),
    -- Tương tự: biên ngày cố định thay cho CURRENT_DATE (xem CHK_EMP_HireDate_Valid)
    CONSTRAINT CHK_WKS_Date_Valid CHECK (ShiftDate >= '2000-01-01' AND ShiftDate <= '2100-12-31')
) ENGINE=InnoDB;

-- A9. WORKS_IN - Bảng associative M:N giữa EMPLOYEE và ZONE
-- PK kép (EmployeeID, ZoneID, WorkDate) - quan hệ M:N có thuộc tính
CREATE TABLE WORKS_IN (
    EmployeeID   INT          NOT NULL,
    ZoneID       INT          NOT NULL,
    WorkDate     DATE         NOT NULL,
    HoursWorked  DECIMAL(4,2) NOT NULL DEFAULT 8.00,
    PRIMARY KEY (EmployeeID, ZoneID, WorkDate),
    CONSTRAINT FK_WKI_Employee
        FOREIGN KEY (EmployeeID) REFERENCES EMPLOYEE(EmployeeID)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT FK_WKI_Zone
        FOREIGN KEY (ZoneID) REFERENCES ZONE(ZoneID)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT CHK_WKI_Hours CHECK (HoursWorked > 0 AND HoursWorked <= 24)
) ENGINE=InnoDB;

-- =====================================================================
-- PHÂN HỆ B: KHÔNG GIAN QUÁN & THỰC ĐƠN (5 bảng)
-- =====================================================================

-- B1. ZONE - Khu vực trong quán (bảng độc lập, không FK)
CREATE TABLE ZONE (
    ZoneID       INT AUTO_INCREMENT PRIMARY KEY,
    ZoneName     VARCHAR(50)  NOT NULL UNIQUE,
    Description  VARCHAR(255) NULL,
    Capacity     INT          NOT NULL DEFAULT 20,
    Status       ENUM('Open','Closed') NOT NULL DEFAULT 'Open',
    CONSTRAINT CHK_ZNE_Capacity CHECK (Capacity > 0)
) ENGINE=InnoDB;

-- B2. DINING_TABLE - Bàn ăn thuộc 1 Zone (FK bắt buộc - total participation)
CREATE TABLE DINING_TABLE (
    TableID       INT AUTO_INCREMENT PRIMARY KEY,
    TableNumber   VARCHAR(10)  NOT NULL UNIQUE,
    ZoneID        INT          NOT NULL,
    Capacity      INT          NOT NULL DEFAULT 4,
    Status        ENUM('Available','Occupied','Reserved','Maintenance') NOT NULL DEFAULT 'Available',
    CONSTRAINT FK_TBL_Zone
        FOREIGN KEY (ZoneID) REFERENCES ZONE(ZoneID)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT CHK_TBL_Capacity CHECK (Capacity > 0 AND Capacity <= 20)
) ENGINE=InnoDB;

-- B3. CATEGORY - Danh mục món (đệ quy qua ParentCategoryID)
CREATE TABLE CATEGORY (
    CategoryID         INT AUTO_INCREMENT PRIMARY KEY,
    CategoryName       VARCHAR(50)  NOT NULL,
    ParentCategoryID   INT          NULL,
    Description        VARCHAR(255) NULL,
    SortOrder          INT          NOT NULL DEFAULT 0,
    CONSTRAINT FK_CAT_Parent
        FOREIGN KEY (ParentCategoryID) REFERENCES CATEGORY(CategoryID)
        ON DELETE SET NULL ON UPDATE CASCADE
    -- Bỏ CHECK (ParentCategoryID <> CategoryID): cùng lý do lỗi 3823 như EMPLOYEE.
) ENGINE=InnoDB;

-- B4. MENU_ITEM - Món ăn trong thực đơn
-- ItemCode là PK có tiền tố MENU001 (sinh bởi trigger)
-- Price có CHECK trên 1 cột (YÊU CẦU 4.1)
CREATE TABLE MENU_ITEM (
    ItemID        INT AUTO_INCREMENT PRIMARY KEY,
    ItemCode      VARCHAR(15)  NOT NULL UNIQUE,
    CategoryID    INT          NOT NULL,
    ItemName      VARCHAR(100) NOT NULL,
    Description   TEXT         NULL,
    Note          VARCHAR(255) NULL,   -- Ghi chú nội bộ (không bắt buộc)
    Price         DECIMAL(10,2) NOT NULL,
    Cost          DECIMAL(10,2) NOT NULL DEFAULT 0,
    Status        ENUM('Available','Unavailable') NOT NULL DEFAULT 'Available',
    ImageURL      VARCHAR(255) NULL,
    CreatedAt     TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT FK_MI_Category
        FOREIGN KEY (CategoryID) REFERENCES CATEGORY(CategoryID)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    -- CHECK trên 1 cột
    CONSTRAINT CHK_MI_Price_Positive CHECK (Price > 0 AND Price <= 5000000),
    CONSTRAINT CHK_MI_Cost_Valid     CHECK (Cost >= 0 AND Cost <= Price),
    CONSTRAINT CHK_MI_Price_Cost     CHECK (Price >= Cost)
) ENGINE=InnoDB;

-- B5. MENU_ITEM_TAG - Thuộc tính đa trị (tag) của món
-- PK kép (ItemID, TagName) - ánh xạ thuộc tính đa trị ItemTags từ EERD
CREATE TABLE MENU_ITEM_TAG (
    ItemID    INT          NOT NULL,
    TagName   VARCHAR(50)  NOT NULL,
    PRIMARY KEY (ItemID, TagName),
    CONSTRAINT FK_MIT_Item
        FOREIGN KEY (ItemID) REFERENCES MENU_ITEM(ItemID)
        ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB;

-- =====================================================================
-- PHÂN HỆ C: ĐẶT MÓN & KHUYẾN MÃI & THANH TOÁN (6 bảng)
-- =====================================================================

-- C1. CUSTOMER - Khách hàng (bảng độc lập)
CREATE TABLE CUSTOMER (
    CustomerID     INT AUTO_INCREMENT PRIMARY KEY,
    CustomerName   VARCHAR(100) NOT NULL,
    Phone          VARCHAR(15)  NULL,
    Email          VARCHAR(100) NULL UNIQUE,
    Address        VARCHAR(255) NULL,
    LoyaltyPoints  INT          NOT NULL DEFAULT 0,
    RegisteredAt   TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    Status         ENUM('Active','Inactive') NOT NULL DEFAULT 'Active',
    CONSTRAINT CHK_CUS_Points CHECK (LoyaltyPoints >= 0),
    CONSTRAINT CHK_CUS_Email_Format CHECK (
        Email IS NULL OR Email REGEXP '^[A-Za-z0-9._%-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$'
    )
) ENGINE=InnoDB;

-- C2. ORDER_TICKET - Đơn hàng (thực thể trung tâm)
-- 3 FK: CustomerID (nullable), TableID (nullable), WaiterID (nullable)
-- TotalAmount là cột dẫn xuất, sinh bởi trigger trên ORDER_LINE
CREATE TABLE ORDER_TICKET (
    OrderID        INT AUTO_INCREMENT PRIMARY KEY,
    CustomerID     INT          NULL,
    TableID        INT          NULL,
    WaiterID       INT          NULL,
    OrderDate      TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    Status         ENUM('Open','Served','Paid','Cancelled') NOT NULL DEFAULT 'Open',
    TotalAmount    DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    Note           VARCHAR(255) NULL,
    CONSTRAINT FK_ORD_Customer
        FOREIGN KEY (CustomerID) REFERENCES CUSTOMER(CustomerID)
        ON DELETE SET NULL ON UPDATE CASCADE,
    CONSTRAINT FK_ORD_Table
        FOREIGN KEY (TableID) REFERENCES DINING_TABLE(TableID)
        ON DELETE SET NULL ON UPDATE CASCADE,
    CONSTRAINT FK_ORD_Waiter
        FOREIGN KEY (WaiterID) REFERENCES WAITER(EmployeeID)
        ON DELETE SET NULL ON UPDATE CASCADE,
    CONSTRAINT CHK_ORD_Total CHECK (TotalAmount >= 0)
) ENGINE=InnoDB;

-- C3. ORDER_LINE - Thực thể yếu của ORDER_TICKET
-- PK kép (OrderID, LineNo) - LineNo là số thứ tự dòng trong đơn
-- SubTotal là cột dẫn xuất = Quantity * UnitPrice
CREATE TABLE ORDER_LINE (
    OrderID     INT           NOT NULL,
    LineNo      INT           NOT NULL,
    ItemID      INT           NOT NULL,
    Quantity    INT           NOT NULL,
    UnitPrice   DECIMAL(10,2) NOT NULL,
    SubTotal    DECIMAL(10,2) GENERATED ALWAYS AS (Quantity * UnitPrice) STORED,
    Note        VARCHAR(255)  NULL,
    -- Trạng thái món trong bếp (phục vụ màn hình Waiter/Cashier)
    -- Pending = chưa xác nhận, Cooking = đang nấu, Ready = đã xong, Served = đã bê ra
    KitchenStatus   ENUM('Pending','Cooking','Ready','Served') NOT NULL DEFAULT 'Pending',
    StatusUpdatedAt TIMESTAMP NULL DEFAULT NULL,
    PRIMARY KEY (OrderID, LineNo),
    CONSTRAINT FK_OL_Order
        FOREIGN KEY (OrderID) REFERENCES ORDER_TICKET(OrderID)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT FK_OL_Item
        FOREIGN KEY (ItemID) REFERENCES MENU_ITEM(ItemID)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT CHK_OL_Quantity CHECK (Quantity > 0 AND Quantity <= 1000),
    CONSTRAINT CHK_OL_Price   CHECK (UnitPrice > 0)
) ENGINE=InnoDB;

-- C4. PROMOTION - Chương trình khuyến mãi (bảng danh mục độc lập)
-- CHECK trên 2 cột: StartDate < EndDate (YÊU CẦU 4.1)
CREATE TABLE PROMOTION (
    PromoID         INT AUTO_INCREMENT PRIMARY KEY,
    PromoCode       VARCHAR(20)  NOT NULL UNIQUE,
    PromoName       VARCHAR(100) NOT NULL,
    Description     VARCHAR(255) NULL,
    DiscountType    ENUM('Percent','Fixed') NOT NULL DEFAULT 'Percent',
    DiscountValue   DECIMAL(10,2) NOT NULL,
    StartDate       DATE         NOT NULL,
    EndDate         DATE         NOT NULL,
    MinOrderValue   DECIMAL(10,2) NOT NULL DEFAULT 0,
    MaxDiscount     DECIMAL(10,2) NULL,
    Status          ENUM('Active','Inactive','Expired') NOT NULL DEFAULT 'Active',
    CONSTRAINT CHK_PRM_Date_Order CHECK (StartDate < EndDate),
    CONSTRAINT CHK_PRM_Discount_Pct CHECK (
        (DiscountType = 'Percent' AND DiscountValue > 0 AND DiscountValue <= 100)
        OR
        (DiscountType = 'Fixed' AND DiscountValue > 0)
    ),
    CONSTRAINT CHK_PRM_MinOrder CHECK (MinOrderValue >= 0)
) ENGINE=InnoDB;

-- C5. APPLIES_PROMO - Bảng associative M:N giữa ORDER và PROMOTION
-- PK kép (OrderID, PromoID)
CREATE TABLE APPLIES_PROMO (
    OrderID      INT           NOT NULL,
    PromoID      INT           NOT NULL,
    AppliedAt    TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    DiscountAmount DECIMAL(10,2) NOT NULL DEFAULT 0,
    PRIMARY KEY (OrderID, PromoID),
    CONSTRAINT FK_AP_Order
        FOREIGN KEY (OrderID) REFERENCES ORDER_TICKET(OrderID)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT FK_AP_Promo
        FOREIGN KEY (PromoID) REFERENCES PROMOTION(PromoID)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT CHK_AP_Discount CHECK (DiscountAmount >= 0)
) ENGINE=InnoDB;

-- C6. INVOICE - Hóa đơn (1:1 với ORDER_TICKET)
-- OrderID UNIQUE để đảm bảo quan hệ 1:1
-- InvoiceNumber có tiền tố INV yyyymmdd + sequence (sinh bởi trigger)
CREATE TABLE INVOICE (
    InvoiceID        INT AUTO_INCREMENT PRIMARY KEY,
    InvoiceNumber    VARCHAR(20)  NOT NULL UNIQUE,
    OrderID          INT          NOT NULL UNIQUE,
    CashierID        INT          NOT NULL,
    InvoiceDate      TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    SubTotal         DECIMAL(12,2) NOT NULL,
    DiscountAmount   DECIMAL(10,2) NOT NULL DEFAULT 0,
    TaxAmount        DECIMAL(12,2) NOT NULL DEFAULT 0,
    FinalAmount      DECIMAL(12,2) NOT NULL,
    PaymentMethod    ENUM('Cash','Card','QR','Transfer') NOT NULL DEFAULT 'Cash',
    PaymentStatus    ENUM('Paid','Unpaid','Refunded') NOT NULL DEFAULT 'Paid',
    CONSTRAINT FK_INV_Order
        FOREIGN KEY (OrderID) REFERENCES ORDER_TICKET(OrderID)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT FK_INV_Cashier
        FOREIGN KEY (CashierID) REFERENCES CASHIER(EmployeeID)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    -- FinalAmount = SubTotal - Discount + Tax (CHECK trên 3 cột)
    CONSTRAINT CHK_INV_Amounts CHECK (
        ABS(FinalAmount - (SubTotal - DiscountAmount + TaxAmount)) < 0.01
    ),
    CONSTRAINT CHK_INV_Amounts_Positive CHECK (SubTotal >= 0 AND FinalAmount >= 0)
) ENGINE=InnoDB;

-- =====================================================================
-- PHÂN HỆ D: KHO & NHẬP HÀNG (5 bảng)
-- =====================================================================

-- D1. SUPPLIER - Nhà cung cấp (bảng độc lập)
CREATE TABLE SUPPLIER (
    SupplierID     INT AUTO_INCREMENT PRIMARY KEY,
    SupplierName   VARCHAR(100) NOT NULL UNIQUE,
    ContactName    VARCHAR(100) NULL,
    Phone          VARCHAR(15)  NOT NULL,
    Email          VARCHAR(100) NULL UNIQUE,
    Address        VARCHAR(255) NULL,
    Status         ENUM('Active','Inactive') NOT NULL DEFAULT 'Active',
    CreatedAt      TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT CHK_SUP_Email_Format CHECK (
        Email IS NULL OR Email REGEXP '^[A-Za-z0-9._%-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$'
    )
) ENGINE=InnoDB;

-- D2. INGREDIENT - Nguyên liệu trong kho
-- StockQuantity có CHECK >= 0
-- SupplierID là FK (nullable vì có thể supplier chưa xác định)
CREATE TABLE INGREDIENT (
    IngredientID    INT AUTO_INCREMENT PRIMARY KEY,
    IngredientName  VARCHAR(100) NOT NULL UNIQUE,
    Unit            VARCHAR(20)  NOT NULL,
    StockQuantity   DECIMAL(10,2) NOT NULL DEFAULT 0,
    MinStockLevel   DECIMAL(10,2) NOT NULL DEFAULT 0,
    UnitCost        DECIMAL(10,2) NOT NULL DEFAULT 0,
    SupplierID      INT          NULL,
    LastUpdated     TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT FK_ING_Supplier
        FOREIGN KEY (SupplierID) REFERENCES SUPPLIER(SupplierID)
        ON DELETE SET NULL ON UPDATE CASCADE,
    CONSTRAINT CHK_ING_Stock   CHECK (StockQuantity >= 0),
    CONSTRAINT CHK_ING_MinLvl  CHECK (MinStockLevel >= 0),
    CONSTRAINT CHK_ING_Cost    CHECK (UnitCost >= 0)
) ENGINE=InnoDB;

-- D3. REQUIRES_INGREDIENT - Bảng associative M:N giữa MENU_ITEM và INGREDIENT
-- (BOM - Bill of Materials: mỗi món cần những nguyên liệu gì)
-- PK kép (ItemID, IngredientID)
CREATE TABLE REQUIRES_INGREDIENT (
    ItemID           INT           NOT NULL,
    IngredientID     INT           NOT NULL,
    QuantityRequired DECIMAL(10,3) NOT NULL,
    Unit             VARCHAR(20)   NOT NULL,
    PRIMARY KEY (ItemID, IngredientID),
    CONSTRAINT FK_RI_Item
        FOREIGN KEY (ItemID) REFERENCES MENU_ITEM(ItemID)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT FK_RI_Ingredient
        FOREIGN KEY (IngredientID) REFERENCES INGREDIENT(IngredientID)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT CHK_RI_Quantity CHECK (QuantityRequired > 0)
) ENGINE=InnoDB;

-- D4. PURCHASE_ORDER - Phiếu nhập hàng
-- POCode có tiền tố PO2026-001 (sinh bởi trigger)
CREATE TABLE PURCHASE_ORDER (
    POID          INT AUTO_INCREMENT PRIMARY KEY,
    POCode        VARCHAR(20)  NOT NULL UNIQUE,
    SupplierID    INT          NOT NULL,
    CreatedBy     INT          NOT NULL,
    OrderDate     TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    ExpectedDate  DATE         NULL,
    ReceivedDate  TIMESTAMP    NULL,
    Status        ENUM('Pending','Approved','Received','Cancelled') NOT NULL DEFAULT 'Pending',
    TotalAmount   DECIMAL(12,2) NOT NULL DEFAULT 0,
    Note          VARCHAR(255) NULL,
    CONSTRAINT FK_PO_Supplier
        FOREIGN KEY (SupplierID) REFERENCES SUPPLIER(SupplierID)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT FK_PO_Creator
        FOREIGN KEY (CreatedBy) REFERENCES EMPLOYEE(EmployeeID)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    -- CHECK trên 2 cột: nếu đã nhận hàng thì ReceivedDate > OrderDate
    CONSTRAINT CHK_PO_Dates CHECK (
        ReceivedDate IS NULL OR ReceivedDate >= OrderDate
    ),
    CONSTRAINT CHK_PO_Total CHECK (TotalAmount >= 0)
) ENGINE=InnoDB;

-- D5. CONTAINS_INGREDIENT - Bảng associative M:N giữa PURCHASE_ORDER và INGREDIENT
-- PK kép (POID, IngredientID)
CREATE TABLE CONTAINS_INGREDIENT (
    POID            INT           NOT NULL,
    IngredientID    INT           NOT NULL,
    QuantityOrdered DECIMAL(10,3) NOT NULL,
    UnitCost        DECIMAL(10,2) NOT NULL,
    SubTotal        DECIMAL(12,2) GENERATED ALWAYS AS (QuantityOrdered * UnitCost) STORED,
    PRIMARY KEY (POID, IngredientID),
    CONSTRAINT FK_CI_PO
        FOREIGN KEY (POID) REFERENCES PURCHASE_ORDER(POID)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT FK_CI_Ingredient
        FOREIGN KEY (IngredientID) REFERENCES INGREDIENT(IngredientID)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT CHK_CI_Quantity CHECK (QuantityOrdered > 0),
    CONSTRAINT CHK_CI_Cost     CHECK (UnitCost >= 0)
) ENGINE=InnoDB;

SET FOREIGN_KEY_CHECKS = 1;

-- =====================================================================
-- Tạo INDEXES để tối ưu truy vấn
-- =====================================================================
CREATE INDEX IDX_EMP_Supervisor      ON EMPLOYEE(SupervisorID);
CREATE INDEX IDX_EMP_Status          ON EMPLOYEE(Status);
CREATE INDEX IDX_EPH_Employee        ON EMPLOYEE_PHONE(EmployeeID);
CREATE INDEX IDX_UAC_Username         ON USER_ACCOUNT(Username);
CREATE INDEX IDX_UAC_Employee         ON USER_ACCOUNT(EmployeeID);
CREATE INDEX IDX_KIT_Station         ON KITCHEN(KitchenStation);
CREATE INDEX IDX_WKS_Employee_Date   ON WORK_SHIFT(EmployeeID, ShiftDate);
CREATE INDEX IDX_WKI_Employee        ON WORKS_IN(EmployeeID);
CREATE INDEX IDX_WKI_Zone            ON WORKS_IN(ZoneID);
CREATE INDEX IDX_TBL_Zone            ON DINING_TABLE(ZoneID);
CREATE INDEX IDX_TBL_Status          ON DINING_TABLE(Status);
CREATE INDEX IDX_CAT_Parent          ON CATEGORY(ParentCategoryID);
CREATE INDEX IDX_MI_Category         ON MENU_ITEM(CategoryID);
CREATE INDEX IDX_MI_Status           ON MENU_ITEM(Status);
CREATE INDEX IDX_MIT_Item            ON MENU_ITEM_TAG(ItemID);
CREATE INDEX IDX_MIT_Tag             ON MENU_ITEM_TAG(TagName);
CREATE INDEX IDX_CUS_Email           ON CUSTOMER(Email);
CREATE INDEX IDX_CUS_Status          ON CUSTOMER(Status);
CREATE INDEX IDX_ORD_Customer        ON ORDER_TICKET(CustomerID);
CREATE INDEX IDX_ORD_Table           ON ORDER_TICKET(TableID);
CREATE INDEX IDX_ORD_Waiter          ON ORDER_TICKET(WaiterID);
CREATE INDEX IDX_ORD_Date            ON ORDER_TICKET(OrderDate);
CREATE INDEX IDX_ORD_Status          ON ORDER_TICKET(Status);
CREATE INDEX IDX_OL_Order            ON ORDER_LINE(OrderID);
CREATE INDEX IDX_OL_Item             ON ORDER_LINE(ItemID);
CREATE INDEX IDX_PRM_Status          ON PROMOTION(Status);
CREATE INDEX IDX_PRM_Date            ON PROMOTION(StartDate, EndDate);
CREATE INDEX IDX_AP_Order            ON APPLIES_PROMO(OrderID);
CREATE INDEX IDX_AP_Promo            ON APPLIES_PROMO(PromoID);
CREATE INDEX IDX_INV_Order           ON INVOICE(OrderID);
CREATE INDEX IDX_INV_Cashier         ON INVOICE(CashierID);
CREATE INDEX IDX_INV_Date            ON INVOICE(InvoiceDate);
CREATE INDEX IDX_SUP_Status          ON SUPPLIER(Status);
CREATE INDEX IDX_ING_Supplier        ON INGREDIENT(SupplierID);
CREATE INDEX IDX_ING_Name            ON INGREDIENT(IngredientName);
CREATE INDEX IDX_RI_Item             ON REQUIRES_INGREDIENT(ItemID);
CREATE INDEX IDX_RI_Ingredient       ON REQUIRES_INGREDIENT(IngredientID);
CREATE INDEX IDX_PO_Supplier         ON PURCHASE_ORDER(SupplierID);
CREATE INDEX IDX_PO_Creator          ON PURCHASE_ORDER(CreatedBy);
CREATE INDEX IDX_PO_Status           ON PURCHASE_ORDER(Status);
CREATE INDEX IDX_PO_Date             ON PURCHASE_ORDER(OrderDate);
CREATE INDEX IDX_CI_PO               ON CONTAINS_INGREDIENT(POID);
CREATE INDEX IDX_CI_Ingredient       ON CONTAINS_INGREDIENT(IngredientID);

-- =====================================================================
-- Thông tin thống kê schema
-- =====================================================================
SELECT 'SCHEMA CREATED SUCCESSFULLY' AS Status,
       (SELECT COUNT(*) FROM information_schema.tables
        WHERE table_schema = 'restaurant_cafe_db') AS TotalTables;
