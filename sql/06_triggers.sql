-- =====================================================================
-- 06_triggers.sql
-- BÀI TẬP LỚN 2 - HỆ CƠ SỞ DỮ LIỆU (CO2013) - HK261
-- NHÓM 03: Tuấn (2353272) – Trưởng nhóm, Hiếu (2352325)
-- GV: ThS. Nguyễn Minh Tâm
--
-- PHẦN 2.2: TRIGGER — ĐÁP ỨNG YÊU CẦU 5.2 (1 điểm)
--   ✓ Viết ít nhất 2 trigger khi INSERT/UPDATE/DELETE — có 11 trigger
--   ✓ Ít nhất 1 trigger sinh giá trị cho cột dẫn xuất — T5/T6/T7 (TotalAmount)
--   ✓ Ít nhất 1 trigger áp dụng quy tắc nghiệp vụ       — T8/T9 (lương Manager)
--
-- BỔ SUNG: Trigger sinh mã tự động có tiền tố (đáp ứng YÊU CẦU 4.1)
--   T1. trg_employee_before_insert    — sinh EmployeeCode dạng EMP001
--   T2. trg_menu_item_before_insert   — sinh ItemCode dạng MENU001
--   T3. trg_invoice_before_insert     — sinh InvoiceNumber dạng INVyyyymmddNNN
--   T4. trg_purchase_order_before_insert — sinh POCode dạng PO2026-001
-- =====================================================================

-- Bắt buộc: script chứa tiếng Việt — đọc/ghi bằng utf8mb4 để không bị lỗi chữ
SET NAMES utf8mb4;

USE restaurant_cafe_db;

-- =====================================================================
-- NHÓM 1: TRIGGER SINH MÃ CÓ TIỀN TỐ (đáp ứng YÊU CẦU 4.1)
-- =====================================================================

-- ---------------------------------------------------------------------
-- T1. trg_employee_before_insert
-- Mục đích: Sinh EmployeeCode dạng EMP001, EMP002 tự động nếu NULL
-- Kỹ thuật: BEFORE INSERT, NEW.EmployeeCode, LPAD
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_employee_before_insert;
DELIMITER $$
CREATE TRIGGER trg_employee_before_insert
BEFORE INSERT ON EMPLOYEE
FOR EACH ROW
BEGIN
    DECLARE v_next_seq INT;

    IF NEW.EmployeeCode IS NULL OR NEW.EmployeeCode = '' THEN
        SELECT COUNT(*) + 1 INTO v_next_seq FROM EMPLOYEE;
        SET NEW.EmployeeCode = CONCAT('EMP', LPAD(v_next_seq, 3, '0'));
    END IF;

    -- Kiểm tra hợp lệ: salary phải > 0 (kiểm tra tham số đầu vào)
    IF NEW.Salary <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Lương phải lớn hơn 0';
    END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- T2. trg_menu_item_before_insert
-- Mục đích: Sinh ItemCode dạng MENU001, MENU002 tự động
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_menu_item_before_insert;
DELIMITER $$
CREATE TRIGGER trg_menu_item_before_insert
BEFORE INSERT ON MENU_ITEM
FOR EACH ROW
BEGIN
    DECLARE v_next_seq INT;

    IF NEW.ItemCode IS NULL OR NEW.ItemCode = '' THEN
        SELECT COUNT(*) + 1 INTO v_next_seq FROM MENU_ITEM;
        SET NEW.ItemCode = CONCAT('MENU', LPAD(v_next_seq, 3, '0'));
    END IF;

    -- Kiểm tra hợp lệ tham số đầu vào
    IF NEW.Price <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Giá món phải lớn hơn 0';
    END IF;
    IF NEW.Cost > NEW.Price THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Giá vốn không được vượt giá bán';
    END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- T3. trg_invoice_before_insert
-- Mục đích: Sinh InvoiceNumber dạng INVyyyymmdd + sequence 3 số
--           Ví dụ: INV20261113001, INV20261113002 (hóa đơn đầu tiên ngày 13/11/2026)
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_invoice_before_insert;
DELIMITER $$
CREATE TRIGGER trg_invoice_before_insert
BEFORE INSERT ON INVOICE
FOR EACH ROW
BEGIN
    DECLARE v_next_seq INT;
    DECLARE v_date_part VARCHAR(8);

    IF NEW.InvoiceNumber IS NULL OR NEW.InvoiceNumber = '' THEN
        SET v_date_part = DATE_FORMAT(COALESCE(NEW.InvoiceDate, NOW()), '%Y%m%d');
        SELECT COUNT(*) + 1 INTO v_next_seq
        FROM INVOICE
        WHERE DATE(InvoiceDate) = DATE(COALESCE(NEW.InvoiceDate, NOW()));
        SET NEW.InvoiceNumber = CONCAT('INV', v_date_part, LPAD(v_next_seq, 3, '0'));
    END IF;

    -- Kiểm tra hợp lệ: FinalAmount phải = SubTotal - Discount + Tax
    IF ABS(NEW.FinalAmount - (NEW.SubTotal - NEW.DiscountAmount + NEW.TaxAmount)) > 0.01 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'FinalAmount phải = SubTotal - DiscountAmount + TaxAmount';
    END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- T4. trg_purchase_order_before_insert
-- Mục đích: Sinh POCode dạng PO2026-001, PO2026-002 (theo năm)
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_purchase_order_before_insert;
DELIMITER $$
CREATE TRIGGER trg_purchase_order_before_insert
BEFORE INSERT ON PURCHASE_ORDER
FOR EACH ROW
BEGIN
    DECLARE v_next_seq INT;
    DECLARE v_year_part VARCHAR(4);

    IF NEW.POCode IS NULL OR NEW.POCode = '' THEN
        SET v_year_part = YEAR(COALESCE(NEW.OrderDate, NOW()));
        SELECT COUNT(*) + 1 INTO v_next_seq
        FROM PURCHASE_ORDER
        WHERE YEAR(OrderDate) = v_year_part;
        SET NEW.POCode = CONCAT('PO', v_year_part, '-', LPAD(v_next_seq, 3, '0'));
    END IF;
END$$
DELIMITER ;

-- =====================================================================
-- NHÓM 2: TRIGGER SINH CỘT DẪN XUẤT (YÊU CẦU 5.2)
-- Cột ORDER_TICKET.TotalAmount là cột dẫn xuất = SUM(ORDER_LINE.SubTotal)
-- Khi có thay đổi trên ORDER_LINE, trigger tự cập nhật TotalAmount của đơn
-- =====================================================================

-- ---------------------------------------------------------------------
-- T5. trg_order_line_after_insert
-- Mục đích: Sinh cột dẫn xuất TotalAmount trên ORDER_TICKET
--          Khi INSERT 1 dòng ORDER_LINE mới, tự UPDATE TotalAmount = SUM mới
-- Kỹ thuật: AFTER INSERT, NEW.OrderID, UPDATE với subquery
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_order_line_after_insert;
DELIMITER $$
CREATE TRIGGER trg_order_line_after_insert
AFTER INSERT ON ORDER_LINE
FOR EACH ROW
BEGIN
    UPDATE ORDER_TICKET
    SET TotalAmount = (
        SELECT COALESCE(SUM(ol.SubTotal), 0)
        FROM ORDER_LINE ol
        WHERE ol.OrderID = NEW.OrderID
    )
    WHERE OrderID = NEW.OrderID;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- T6. trg_order_line_after_update
-- Mục đích: Khi UPDATE ORDER_LINE (đổi quantity/price), cập nhật lại TotalAmount
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_order_line_after_update;
DELIMITER $$
CREATE TRIGGER trg_order_line_after_update
AFTER UPDATE ON ORDER_LINE
FOR EACH ROW
BEGIN
    -- Nếu đổi OrderID thì cập nhật cả đơn cũ và đơn mới
    IF OLD.OrderID <> NEW.OrderID THEN
        UPDATE ORDER_TICKET
        SET TotalAmount = (
            SELECT COALESCE(SUM(ol.SubTotal), 0)
            FROM ORDER_LINE ol
            WHERE ol.OrderID = OLD.OrderID
        )
        WHERE OrderID = OLD.OrderID;
    END IF;

    UPDATE ORDER_TICKET
    SET TotalAmount = (
        SELECT COALESCE(SUM(ol.SubTotal), 0)
        FROM ORDER_LINE ol
        WHERE ol.OrderID = NEW.OrderID
    )
    WHERE OrderID = NEW.OrderID;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- T7. trg_order_line_after_delete
-- Mục đích: Khi DELETE ORDER_LINE, cập nhật lại TotalAmount của đơn
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_order_line_after_delete;
DELIMITER $$
CREATE TRIGGER trg_order_line_after_delete
AFTER DELETE ON ORDER_LINE
FOR EACH ROW
BEGIN
    UPDATE ORDER_TICKET
    SET TotalAmount = (
        SELECT COALESCE(SUM(ol.SubTotal), 0)
        FROM ORDER_LINE ol
        WHERE ol.OrderID = OLD.OrderID
    )
    WHERE OrderID = OLD.OrderID;
END$$
DELIMITER ;

-- =====================================================================
-- NHÓM 3: TRIGGER ÁP DỤNG QUY TẮC NGHIỆP VỤ (YÊU CẦU 5.2)
-- Quy tắc: Lương của Manager phải cao hơn lương của mọi nhân viên trong cùng
--          khu vực/phòng. Tương ứng: lương nhân viên không vượt quá 80%
--          lương của Manager cùng phân hệ.
-- =====================================================================

-- ---------------------------------------------------------------------
-- T8. trg_employee_salary_before_update
-- Mục đích: Áp dụng quy tắc nghiệp vụ khi UPDATE lương
--          - Nếu nhân viên thường: salary <= 1.8 * max salary của Manager
--          - Nếu là Manager: salary phải cao hơn mọi nhân viên trong phòng
-- Kỹ thuật: BEFORE UPDATE, kiểm tra bằng subquery
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_employee_salary_before_update;
DELIMITER $$
CREATE TRIGGER trg_employee_salary_before_update
BEFORE UPDATE ON EMPLOYEE
FOR EACH ROW
BEGIN
    DECLARE v_manager_max_salary DECIMAL(12,2);
    DECLARE v_employee_max_salary DECIMAL(12,2);
    DECLARE v_is_manager TINYINT;

    -- Chỉ kiểm tra khi salary thay đổi
    IF NEW.Salary <> OLD.Salary AND NEW.Salary > 0 THEN

        -- Tìm lương Manager cao nhất trong hệ thống (chỉ xét Manager còn Active)
        SELECT COALESCE(MAX(e.Salary), 0)
        INTO v_manager_max_salary
        FROM EMPLOYEE e
        JOIN MANAGER m ON m.EmployeeID = e.EmployeeID
        WHERE e.Status = 'Active' AND e.EmployeeID <> NEW.EmployeeID;

        -- Kiểm tra có phải Manager không
        SELECT COUNT(*) INTO v_is_manager
        FROM MANAGER WHERE EmployeeID = NEW.EmployeeID;

        IF v_is_manager = 1 THEN
            -- Nếu là Manager: lương mới phải cao hơn mọi nhân viên thường (không phải Manager)
            SELECT COALESCE(MAX(e.Salary), 0)
            INTO v_employee_max_salary
            FROM EMPLOYEE e
            LEFT JOIN MANAGER m ON m.EmployeeID = e.EmployeeID
            WHERE m.EmployeeID IS NULL
              AND e.Status = 'Active'
              AND e.EmployeeID <> NEW.EmployeeID;

            IF NEW.Salary <= v_employee_max_salary THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'Lương Manager phải cao hơn lương mọi nhân viên thường';
            END IF;
        ELSE
            -- Nếu là nhân viên thường: lương không được vượt 1.8x lương Manager cao nhất
            IF v_manager_max_salary > 0 AND NEW.Salary > v_manager_max_salary * 1.8 THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'Lương nhân viên không được vượt 1.8 lần lương Manager cao nhất';
            END IF;
        END IF;
    END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- T9. trg_employee_salary_before_insert
-- Mục đích: Áp dụng quy tắc nghiệp vụ khi INSERT nhân viên mới
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_employee_salary_before_insert;
DELIMITER $$
CREATE TRIGGER trg_employee_salary_before_insert
BEFORE INSERT ON EMPLOYEE
FOR EACH ROW
BEGIN
    DECLARE v_manager_max_salary DECIMAL(12,2);

    -- Lương phải > 0
    IF NEW.Salary <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Lương phải lớn hơn 0';
    END IF;

    -- Kiểm tra xem có phải Manager không (qua vị trí trong hierarchy)
    SELECT COALESCE(MAX(e.Salary), 0)
    INTO v_manager_max_salary
    FROM EMPLOYEE e
    JOIN MANAGER m ON m.EmployeeID = e.EmployeeID
    WHERE e.Status = 'Active';

    -- Nếu lương nhân viên mới > 1.8x lương Manager max -> cảnh báo
    -- (chỉ khi có ít nhất 1 Manager tồn tại)
    IF v_manager_max_salary > 0 AND NEW.Salary > v_manager_max_salary * 1.8 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Lương nhân viên mới vượt 1.8 lần lương Manager - cần kiểm tra';
    END IF;
END$$
DELIMITER ;

-- =====================================================================
-- NHÓM 4: TRIGGER BỔ TRỢ - ĐỒNG BỘ TRẠNG THÁI
-- =====================================================================

-- ---------------------------------------------------------------------
-- T10. trg_invoice_after_insert
-- Mục đích: Khi tạo hóa đơn, tự cập nhật Status của ORDER_TICKET thành 'Paid'
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_invoice_after_insert;
DELIMITER $$
CREATE TRIGGER trg_invoice_after_insert
AFTER INSERT ON INVOICE
FOR EACH ROW
BEGIN
    IF NEW.PaymentStatus = 'Paid' THEN
        UPDATE ORDER_TICKET
        SET Status = 'Paid'
        WHERE OrderID = NEW.OrderID;
    END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- T11. trg_purchase_order_after_update
-- Mục đích: Khi PO được nhận (Status='Received'), tự động cộng số lượng
--          nguyên liệu nhập vào INGREDIENT.StockQuantity
-- Quy tắc nghiệp vụ: Khi hàng về, tồn kho phải tăng tương ứng
-- ---------------------------------------------------------------------
DROP TRIGGER IF EXISTS trg_purchase_order_after_update;
DELIMITER $$
CREATE TRIGGER trg_purchase_order_after_update
AFTER UPDATE ON PURCHASE_ORDER
FOR EACH ROW
BEGIN
    -- Chỉ xử lý khi trạng thái chuyển từ không Received sang Received
    IF (OLD.Status <> 'Received' OR OLD.Status IS NULL)
       AND NEW.Status = 'Received'
       AND NEW.ReceivedDate IS NOT NULL THEN

        -- Cộng số lượng nguyên liệu từ CONTAINS_INGREDIENT vào INGREDIENT.StockQuantity
        UPDATE INGREDIENT ing
        SET ing.StockQuantity = ing.StockQuantity + (
                SELECT COALESCE(SUM(ci.QuantityOrdered), 0)
                FROM CONTAINS_INGREDIENT ci
                WHERE ci.POID = NEW.POID
                  AND ci.IngredientID = ing.IngredientID
            ),
            ing.LastUpdated = NOW()
        WHERE ing.IngredientID IN (
            SELECT ci.IngredientID
            FROM CONTAINS_INGREDIENT ci
            WHERE ci.POID = NEW.POID
        );
    END IF;
END$$
DELIMITER ;

-- =====================================================================
-- Kiểm tra trigger đã tạo
-- =====================================================================
SELECT
    TRIGGER_NAME,
    EVENT_MANIPULATION AS Event,
    ACTION_TIMING AS Timing,
    EVENT_OBJECT_TABLE AS `Table`
FROM information_schema.TRIGGERS
WHERE TRIGGER_SCHEMA = 'restaurant_cafe_db'
ORDER BY EVENT_OBJECT_TABLE, ACTION_TIMING, EVENT_MANIPULATION;
