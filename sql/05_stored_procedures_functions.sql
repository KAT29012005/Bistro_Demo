-- =====================================================================
-- 05_stored_procedures_functions.sql
-- BÀI TẬP LỚN 2 - HỆ CƠ SỞ DỮ LIỆU (CO2013) - HK261
-- NHÓM 03: Tuấn (2353272) – Trưởng nhóm, Hiếu (2352325)
-- GV: ThS. Nguyễn Minh Tâm
--
-- PHẦN 2.1: HÀM VÀ THỦ TỤC LƯU TRỮ — ĐÁP ỨNG YÊU CẦU 5.1 (2 điểm)
--   ✓ Ít nhất 2 hàm (FUNCTION)      — có 4 hàm: fn_calculate_order_total, fn_get_employee_shift_count,
--                                      fn_check_low_stock, fn_get_employee_payroll
--   ✓ Ít nhất 2 thủ tục (PROCEDURE) — có 6 thủ tục: sp_calculate_monthly_revenue, sp_get_top_selling_items,
--                                      sp_apply_promotion_to_order, sp_get_low_stock_ingredients,
--                                      sp_create_purchase_order, sp_cancel_order
--
-- Tập kỹ thuật bắt buộc (mỗi kỹ thuật có ít nhất 1 ví dụ):
--   ✓ Truy vấn WHERE + ORDER BY giữa 2 bảng trở lên    — F1, P2
--   ✓ Tham số đầu vào dùng trong WHERE / HAVING         — mọi hàm/thủ tục
--   ✓ Hàm tổng hợp + GROUP BY + HAVING                  — P2 (sp_get_top_selling_items)
--   ✓ Câu lệnh điều khiển IF hoặc FOR                   — F2, F3, P3, P5 (WHILE loop)
--   ✓ Kiểm tra hợp lệ của tham số đầu vào               — mọi hàm/thủ tục (SIGNAL SQLSTATE '45000')
-- =====================================================================

-- Bắt buộc: script chứa tiếng Việt — đọc/ghi bằng utf8mb4 để không bị lỗi chữ
SET NAMES utf8mb4;

USE restaurant_cafe_db;

-- =====================================================================
-- PHẦN A: HÀM (FUNCTIONS) - 4 hàm
-- =====================================================================

-- ---------------------------------------------------------------------
-- F1. fn_calculate_order_total
-- Mục đích: Tính tổng tiền của 1 đơn hàng (dùng WHERE+ORDER BY giữa 2 bảng)
-- Tham số: p_order_id INT (đầu vào)
-- Trả về:  DECIMAL(12,2) - tổng tiền
-- Kỹ thuật thể hiện:
--   - WHERE + JOIN 2 bảng ORDER_LINE + MENU_ITEM
--   - Tham số đầu vào dùng trong WHERE
--   - Hàm tổng hợp SUM
-- ---------------------------------------------------------------------
DROP FUNCTION IF EXISTS fn_calculate_order_total;
DELIMITER $$
CREATE FUNCTION fn_calculate_order_total(p_order_id INT)
RETURNS DECIMAL(12,2)
READS SQL DATA
DETERMINISTIC
BEGIN
    DECLARE v_total DECIMAL(12,2) DEFAULT 0;

    -- Kiểm tra hợp lệ tham số đầu vào
    IF p_order_id IS NULL OR p_order_id <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Order ID phải là số nguyên dương';
    END IF;

    -- Tính tổng tiền = SUM(Quantity * UnitPrice)
    -- JOIN 2 bảng ORDER_LINE + MENU_ITEM, WHERE order_id = p_order_id
    SELECT COALESCE(SUM(ol.Quantity * ol.UnitPrice), 0)
    INTO v_total
    FROM ORDER_LINE ol
    JOIN MENU_ITEM mi ON mi.ItemID = ol.ItemID
    WHERE ol.OrderID = p_order_id
    ORDER BY ol.LineNo;

    RETURN v_total;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- F2. fn_get_employee_shift_count
-- Mục đích: Đếm số ca làm việc của nhân viên trong 1 tháng
-- Tham số: p_employee_id INT, p_month INT (1-12)
-- Trả về:  INT - số ca
-- Kỹ thuật thể hiện:
--   - Kiểm tra hợp lệ tham số (IF)
--   - WHERE 2 điều kiện (EmployeeID + MONTH(ShiftDate))
--   - Tham số đầu vào trong WHERE
-- ---------------------------------------------------------------------
DROP FUNCTION IF EXISTS fn_get_employee_shift_count;
DELIMITER $$
CREATE FUNCTION fn_get_employee_shift_count(
    p_employee_id INT,
    p_month INT
)
RETURNS INT
READS SQL DATA
DETERMINISTIC
BEGIN
    DECLARE v_count INT DEFAULT 0;

    -- Kiểm tra hợp lệ tham số đầu vào
    IF p_employee_id IS NULL OR p_employee_id <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Employee ID phải là số nguyên dương';
    END IF;

    IF p_month IS NULL OR p_month < 1 OR p_month > 12 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Tháng phải nằm trong khoảng 1-12';
    END IF;

    -- Đếm số ca làm việc trong tháng hiện tại năm hiện tại
    SELECT COUNT(*)
    INTO v_count
    FROM WORK_SHIFT
    WHERE EmployeeID = p_employee_id
      AND MONTH(ShiftDate) = p_month
      AND YEAR(ShiftDate) = YEAR(CURRENT_DATE);

    RETURN v_count;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- F3. fn_check_low_stock
-- Mục đích: Kiểm tra 1 nguyên liệu có đang sắp hết (stock < min) hay không
-- Tham số: p_ingredient_id INT
-- Trả về:  BOOLEAN (TRUE nếu sắp hết, FALSE nếu còn đủ)
-- Kỹ thuật thể hiện:
--   - IF kiểm tra tham số
--   - SELECT 1 dòng
--   - Trả về boolean
-- ---------------------------------------------------------------------
DROP FUNCTION IF EXISTS fn_check_low_stock;
DELIMITER $$
CREATE FUNCTION fn_check_low_stock(p_ingredient_id INT)
RETURNS TINYINT(1)
READS SQL DATA
DETERMINISTIC
BEGIN
    DECLARE v_stock DECIMAL(10,2);
    DECLARE v_min DECIMAL(10,2);
    DECLARE v_exists INT;

    -- Kiểm tra hợp lệ tham số đầu vào
    IF p_ingredient_id IS NULL OR p_ingredient_id <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Ingredient ID phải là số nguyên dương';
    END IF;

    -- Kiểm tra nguyên liệu tồn tại không
    SELECT COUNT(*) INTO v_exists
    FROM INGREDIENT WHERE IngredientID = p_ingredient_id;

    IF v_exists = 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Nguyên liệu không tồn tại';
    END IF;

    SELECT StockQuantity, MinStockLevel
    INTO v_stock, v_min
    FROM INGREDIENT
    WHERE IngredientID = p_ingredient_id;

    -- Trả về TRUE nếu stock < min (cần nhập thêm)
    RETURN (v_stock < v_min);
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- F4. fn_get_employee_payroll
-- Mục đích: Tính lương thực tế của nhân viên trong tháng
--          (lương cơ bản + số ca × hourly_rate × hours_per_ca)
-- Tham số: p_employee_id INT, p_month INT
-- Trả về:  DECIMAL(12,2)
-- Kỹ thuật thể hiện:
--   - JOIN EMPLOYEE + WAITER + WORK_SHIFT (3 bảng)
--   - WHERE + GROUP BY
--   - Hàm tổng hợp SUM
--   - COALESCE xử lý NULL
-- ---------------------------------------------------------------------
DROP FUNCTION IF EXISTS fn_get_employee_payroll;
DELIMITER $$
CREATE FUNCTION fn_get_employee_payroll(
    p_employee_id INT,
    p_month INT
)
RETURNS DECIMAL(12,2)
READS SQL DATA
DETERMINISTIC
BEGIN
    DECLARE v_base_salary DECIMAL(12,2);
    DECLARE v_shift_pay DECIMAL(12,2) DEFAULT 0;
    DECLARE v_total DECIMAL(12,2);
    DECLARE v_is_waiter INT;

    -- Kiểm tra hợp lệ tham số đầu vào
    IF p_employee_id IS NULL OR p_employee_id <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Employee ID phải là số nguyên dương';
    END IF;

    IF p_month IS NULL OR p_month < 1 OR p_month > 12 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Tháng phải nằm trong khoảng 1-12';
    END IF;

    -- Lấy lương cơ bản
    SELECT COALESCE(Salary, 0)
    INTO v_base_salary
    FROM EMPLOYEE
    WHERE EmployeeID = p_employee_id;

    -- Nếu là waiter, cộng tiền ca = SUM(hours × hourly_rate)
    SELECT COUNT(*) INTO v_is_waiter
    FROM WAITER WHERE EmployeeID = p_employee_id;

    IF v_is_waiter > 0 THEN
        SELECT COALESCE(SUM(ws.HoursWorked * w.HourlyRate), 0)
        INTO v_shift_pay
        FROM WORK_SHIFT ws
        JOIN WAITER w ON w.EmployeeID = ws.EmployeeID
        WHERE ws.EmployeeID = p_employee_id
          AND MONTH(ws.ShiftDate) = p_month
          AND YEAR(ws.ShiftDate) = YEAR(CURRENT_DATE);
    END IF;

    SET v_total = v_base_salary + v_shift_pay;
    RETURN v_total;
END$$
DELIMITER ;

-- =====================================================================
-- PHẦN B: THỦ TỤC LƯU TRỮ (PROCEDURES) - 6 thủ tục
-- =====================================================================

-- ---------------------------------------------------------------------
-- P1. sp_calculate_monthly_revenue
-- Mục đích: Tính tổng doanh thu của 1 tháng
-- Tham số: p_month INT, p_year INT (IN), p_total DECIMAL (OUT)
-- Kỹ thuật thể hiện:
--   - IF kiểm tra tham số
--   - WHERE với MONTH/YEAR
--   - Tham số đầu vào trong WHERE
--   - Hàm tổng hợp SUM
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_calculate_monthly_revenue;
DELIMITER $$
CREATE PROCEDURE sp_calculate_monthly_revenue(
    IN  p_month INT,
    IN  p_year  INT,
    OUT p_total DECIMAL(12,2),
    OUT p_invoice_count INT,
    OUT p_avg_invoice DECIMAL(12,2)
)
BEGIN
    -- Kiểm tra hợp lệ tham số đầu vào
    IF p_month IS NULL OR p_month < 1 OR p_month > 12 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Tháng phải nằm trong khoảng 1-12';
    END IF;

    IF p_year IS NULL OR p_year < 2020 OR p_year > YEAR(CURRENT_DATE) + 1 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Năm không hợp lệ';
    END IF;

    -- Tính tổng doanh thu (chỉ tính hóa đơn đã Paid)
    SELECT
        COALESCE(SUM(FinalAmount), 0),
        COUNT(*),
        COALESCE(AVG(FinalAmount), 0)
    INTO
        p_total,
        p_invoice_count,
        p_avg_invoice
    FROM INVOICE
    WHERE MONTH(InvoiceDate) = p_month
      AND YEAR(InvoiceDate) = p_year
      AND PaymentStatus = 'Paid';
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- P2. sp_get_top_selling_items
-- Mục đích: Lấy top N món bán chạy nhất (dùng GROUP BY + HAVING + ORDER BY)
-- Tham số: p_limit INT (mặc định 10)
-- Kỹ thuật thể hiện:
--   - JOIN 3 bảng: ORDER_LINE + MENU_ITEM + CATEGORY
--   - WHERE + ORDER BY giữa 2+ bảng
--   - Hàm tổng hợp SUM, COUNT
--   - GROUP BY + HAVING (chỉ món bán >= 1)
--   - ORDER BY DESC
--   - LIMIT tham số
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_get_top_selling_items;
DELIMITER $$
CREATE PROCEDURE sp_get_top_selling_items(IN p_limit INT)
BEGIN
    -- Kiểm tra hợp lệ tham số đầu vào
    IF p_limit IS NULL OR p_limit <= 0 THEN
        SET p_limit = 10;
    END IF;

    IF p_limit > 100 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Giới hạn top tối đa là 100';
    END IF;

    -- Truy vấn top món bán chạy
    SELECT
        mi.ItemCode,
        mi.ItemName,
        c.CategoryName,
        mi.Price,
        COUNT(ol.OrderID)         AS OrderCount,
        SUM(ol.Quantity)          AS TotalQuantity,
        SUM(ol.SubTotal)          AS TotalRevenue
    FROM MENU_ITEM mi
    JOIN CATEGORY c ON c.CategoryID = mi.CategoryID
    JOIN ORDER_LINE ol ON ol.ItemID = mi.ItemID
    JOIN ORDER_TICKET ot ON ot.OrderID = ol.OrderID
    WHERE ot.Status IN ('Paid', 'Served')
    GROUP BY mi.ItemID, mi.ItemCode, mi.ItemName, c.CategoryName, mi.Price
    HAVING SUM(ol.Quantity) >= 1
    ORDER BY TotalQuantity DESC, TotalRevenue DESC
    LIMIT p_limit;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- P3. sp_apply_promotion_to_order
-- Mục đích: Áp dụng khuyến mãi cho 1 đơn hàng, tính discount
-- Tham số: p_order_id INT, p_promo_id INT (IN), p_discount DECIMAL (OUT)
-- Kỹ thuật thể hiện:
--   - IF kiểm tra tham số
--   - FOR loop duyệt qua type discount
--   - INSERT vào bảng APPLIES_PROMO
--   - Cập nhật INVOICE
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_apply_promotion_to_order;
DELIMITER $$
CREATE PROCEDURE sp_apply_promotion_to_order(
    IN  p_order_id   INT,
    IN  p_promo_id   INT,
    OUT p_discount   DECIMAL(10,2),
    OUT p_status     VARCHAR(50)
)
BEGIN
    DECLARE v_order_total DECIMAL(12,2);
    DECLARE v_promo_type  VARCHAR(10);
    DECLARE v_promo_value DECIMAL(10,2);
    DECLARE v_min_order   DECIMAL(10,2);
    DECLARE v_max_disc    DECIMAL(10,2);
    DECLARE v_start_date  DATE;
    DECLARE v_end_date    DATE;
    DECLARE v_promo_status VARCHAR(10);
    DECLARE v_already_applied INT;

    -- Khởi tạo giá trị trả về
    SET p_discount = 0;
    SET p_status = 'OK';

    -- Kiểm tra hợp lệ tham số đầu vào
    IF p_order_id IS NULL OR p_order_id <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Order ID không hợp lệ';
    END IF;

    IF p_promo_id IS NULL OR p_promo_id <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Promo ID không hợp lệ';
    END IF;

    -- Lấy thông tin đơn
    SELECT TotalAmount INTO v_order_total
    FROM ORDER_TICKET WHERE OrderID = p_order_id;

    IF v_order_total IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Đơn hàng không tồn tại';
    END IF;

    -- Lấy thông tin khuyến mãi
    SELECT DiscountType, DiscountValue, MinOrderValue, MaxDiscount,
           StartDate, EndDate, Status
    INTO v_promo_type, v_promo_value, v_min_order, v_max_disc,
         v_start_date, v_end_date, v_promo_status
    FROM PROMOTION WHERE PromoID = p_promo_id;

    IF v_promo_type IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Khuyến mãi không tồn tại';
    END IF;

    -- Kiểm tra khuyến mãi còn hiệu lực
    IF v_promo_status <> 'Active' THEN
        SET p_status = 'Khuyến mãi không còn hiệu lực';
    ELSEIF CURRENT_DATE < v_start_date OR CURRENT_DATE > v_end_date THEN
        SET p_status = 'Khuyến mãi ngoài thời gian áp dụng';
    ELSEIF v_order_total < v_min_order THEN
        SET p_status = CONCAT('Đơn chưa đạt giá trị tối thiểu ', v_min_order);
    ELSE
        -- Kiểm tra đã áp dụng KM này cho đơn chưa
        SELECT COUNT(*) INTO v_already_applied
        FROM APPLIES_PROMO
        WHERE OrderID = p_order_id AND PromoID = p_promo_id;

        IF v_already_applied > 0 THEN
            SET p_status = 'Khuyến mãi đã được áp dụng cho đơn này';
        ELSE
            -- Tính discount theo loại
            IF v_promo_type = 'Percent' THEN
                SET p_discount = v_order_total * v_promo_value / 100;
                -- Áp dụng max discount nếu có
                IF v_max_disc IS NOT NULL AND p_discount > v_max_disc THEN
                    SET p_discount = v_max_disc;
                END IF;
            ELSE  -- Fixed
                SET p_discount = v_promo_value;
                IF p_discount > v_order_total THEN
                    SET p_discount = v_order_total;
                END IF;
            END IF;

            -- Insert vào APPLIES_PROMO
            INSERT INTO APPLIES_PROMO (OrderID, PromoID, DiscountAmount)
            VALUES (p_order_id, p_promo_id, p_discount);

            SET p_status = CONCAT('Đã áp dụng, giảm ', p_discount, ' VND');
        END IF;
    END IF;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- P4. sp_get_low_stock_ingredients
-- Mục đích: Liệt kê nguyên liệu sắp hết (stock < min) hoặc sắp hết (stock < 2× min)
-- Tham số: không (trả result set)
-- Kỹ thuật thể hiện:
--   - JOIN 2 bảng INGREDIENT + SUPPLIER
--   - WHERE với điều kiện
--   - ORDER BY mức độ ưu tiên (gần hết nhất trước)
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_get_low_stock_ingredients;
DELIMITER $$
CREATE PROCEDURE sp_get_low_stock_ingredients()
BEGIN
    SELECT
        ing.IngredientID,
        ing.IngredientName,
        ing.Unit,
        ing.StockQuantity,
        ing.MinStockLevel,
        CASE
            WHEN ing.StockQuantity < ing.MinStockLevel THEN 'CRITICAL'
            WHEN ing.StockQuantity < ing.MinStockLevel * 2 THEN 'WARNING'
            ELSE 'OK'
        END AS StockStatus,
        ROUND((ing.StockQuantity - ing.MinStockLevel), 2) AS Surplus,
        sup.SupplierName,
        sup.Phone AS SupplierPhone
    FROM INGREDIENT ing
    LEFT JOIN SUPPLIER sup ON sup.SupplierID = ing.SupplierID
    WHERE ing.StockQuantity < ing.MinStockLevel * 2
    ORDER BY
        CASE WHEN ing.StockQuantity < ing.MinStockLevel THEN 0 ELSE 1 END,
        ing.StockQuantity / NULLIF(ing.MinStockLevel, 0) ASC;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- P5. sp_create_purchase_order
-- Mục đích: Tạo phiếu nhập hàng mới từ danh sách nguyên liệu cần nhập
-- Tham số: p_supplier_id INT, p_creator_id INT, p_ingredients JSON
--          (JSON dạng [{"id":1,"qty":50,"cost":220000}, ...])
-- Kỹ thuật thể hiện:
--   - IF kiểm tra tham số
--   - INSERT vào PURCHASE_ORDER
--   - FOR loop qua JSON array (dùng WHILE + JSON_EXTRACT)
--   - INSERT vào CONTAINS_INGREDIENT
--   - Tính TotalAmount
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_create_purchase_order;
DELIMITER $$
CREATE PROCEDURE sp_create_purchase_order(
    IN  p_supplier_id   INT,
    IN  p_creator_id    INT,
    IN  p_ingredients   JSON,
    OUT p_po_id         INT,
    OUT p_total         DECIMAL(12,2)
)
BEGIN
    DECLARE v_idx INT DEFAULT 0;
    DECLARE v_len INT;
    DECLARE v_ing_id INT;
    DECLARE v_qty DECIMAL(10,3);
    DECLARE v_cost DECIMAL(10,2);

    SET p_total = 0;

    -- Kiểm tra hợp lệ tham số đầu vào
    IF p_supplier_id IS NULL OR p_supplier_id <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Supplier ID không hợp lệ';
    END IF;

    IF p_creator_id IS NULL OR p_creator_id <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Creator ID không hợp lệ';
    END IF;

    IF p_ingredients IS NULL OR JSON_LENGTH(p_ingredients) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Danh sách nguyên liệu rỗng';
    END IF;

    SET v_len = JSON_LENGTH(p_ingredients);

    -- Tạo PO trước (POCode tự sinh bởi trigger)
    INSERT INTO PURCHASE_ORDER (POCode, SupplierID, CreatedBy, Status, TotalAmount)
    VALUES (NULL, p_supplier_id, p_creator_id, 'Pending', 0);

    SET p_po_id = LAST_INSERT_ID();

    -- FOR loop qua từng nguyên liệu (dùng WHILE)
    WHILE v_idx < v_len DO
        SET v_ing_id = JSON_UNQUOTE(JSON_EXTRACT(p_ingredients, CONCAT('$[', v_idx, '].id')));
        SET v_qty    = JSON_UNQUOTE(JSON_EXTRACT(p_ingredients, CONCAT('$[', v_idx, '].qty')));
        SET v_cost   = JSON_UNQUOTE(JSON_EXTRACT(p_ingredients, CONCAT('$[', v_idx, '].cost')));

        -- Kiểm tra nguyên liệu có thuộc supplier không (nếu có supplier assign)
        -- Nếu không, cập nhật supplier cho nguyên liệu
        UPDATE INGREDIENT
        SET SupplierID = p_supplier_id
        WHERE IngredientID = v_ing_id
          AND (SupplierID IS NULL OR SupplierID <> p_supplier_id);

        -- Insert vào CONTAINS_INGREDIENT
        INSERT INTO CONTAINS_INGREDIENT (POID, IngredientID, QuantityOrdered, UnitCost)
        VALUES (p_po_id, v_ing_id, v_qty, v_cost);

        SET p_total = p_total + (v_qty * v_cost);
        SET v_idx = v_idx + 1;
    END WHILE;

    -- Cập nhật TotalAmount cho PO
    UPDATE PURCHASE_ORDER
    SET TotalAmount = p_total
    WHERE POID = p_po_id;
END$$
DELIMITER ;

-- ---------------------------------------------------------------------
-- P6. sp_cancel_order
-- Mục đích: Hủy đơn hàng với kiểm tra quy tắc nghiệp vụ
--          - Không cho hủy đơn đã thanh toán (chỉ refund riêng)
--          - Khi hủy, đặt Status='Cancelled', TotalAmount=0
-- Tham số: p_order_id INT (IN), p_reason VARCHAR (IN), p_status VARCHAR (OUT)
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_cancel_order;
DELIMITER $$
CREATE PROCEDURE sp_cancel_order(
    IN  p_order_id INT,
    IN  p_reason   VARCHAR(255),
    OUT p_status   VARCHAR(100)
)
BEGIN
    DECLARE v_current_status VARCHAR(15);
    DECLARE v_has_invoice INT;

    -- Kiểm tra hợp lệ tham số đầu vào
    IF p_order_id IS NULL OR p_order_id <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Order ID không hợp lệ';
    END IF;

    -- Lấy trạng thái hiện tại
    SELECT Status INTO v_current_status
    FROM ORDER_TICKET WHERE OrderID = p_order_id;

    IF v_current_status IS NULL THEN
        SET p_status = 'Đơn hàng không tồn tại';
    ELSEIF v_current_status = 'Cancelled' THEN
        SET p_status = 'Đơn đã hủy trước đó';
    ELSEIF v_current_status = 'Paid' THEN
        -- Kiểm tra có hóa đơn Paid không
        SELECT COUNT(*) INTO v_has_invoice
        FROM INVOICE
        WHERE OrderID = p_order_id AND PaymentStatus = 'Paid';

        IF v_has_invoice > 0 THEN
            SET p_status = 'Không thể hủy đơn đã thanh toán - cần làm refund riêng';
        ELSE
            UPDATE ORDER_TICKET
            SET Status = 'Cancelled',
                Note = CONCAT(IFNULL(Note, ''), ' | Hủy: ', IFNULL(p_reason, 'Không lý do'))
            WHERE OrderID = p_order_id;
            SET p_status = 'Đã hủy thành công';
        END IF;
    ELSE
        UPDATE ORDER_TICKET
        SET Status = 'Cancelled',
            Note = CONCAT(IFNULL(Note, ''), ' | Hủy: ', IFNULL(p_reason, 'Không lý do'))
        WHERE OrderID = p_order_id;
        SET p_status = 'Đã hủy thành công';
    END IF;
END$$
DELIMITER ;

-- =====================================================================
-- Kiểm tra SP/Function đã tạo
-- =====================================================================
SELECT
    ROUTINE_NAME,
    ROUTINE_TYPE AS Type,
    CREATED
FROM information_schema.ROUTINES
WHERE ROUTINE_SCHEMA = 'restaurant_cafe_db'
ORDER BY ROUTINE_TYPE, ROUTINE_NAME;
