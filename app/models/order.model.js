// ============================================================
// models/order.model.js
// Model cho ORDER_TICKET + ORDER_LINE + INVOICE
// Hỗ trợ Phần 3.3: màn hình ≥2 bảng
// ============================================================
const db = require('../config/db.config');
const { hasTrigger, datePart } = require('../config/schema.util');
const memberModel = require('./member.model');

// Thu ngân nhận 2 phương thức: tiền mặt và chuyển khoản
const PAYMENT_METHODS = ['Cash', 'Transfer'];
const PAYMENT_LABELS = { Cash: 'Tiền mặt', Transfer: 'Chuyển khoản' };
const LINE_STATUSES = ['Pending', 'Cooking', 'Ready', 'Served'];

// Lấy danh sách đơn hàng - JOIN CUSTOMER + DINING_TABLE + WAITER (4 bảng)
async function getAll({ status, customer_id, page = 1, limit = 15 } = {}) {
  const offset = (Math.max(1, page) - 1) * limit;
  const conditions = [];
  const params = [];

  if (status) {
    conditions.push('o.Status = ?');
    params.push(status);
  }
  if (customer_id) {
    conditions.push('o.CustomerID = ?');
    params.push(customer_id);
  }

  const whereClause = conditions.length > 0 ? 'WHERE ' + conditions.join(' AND ') : '';

  const sql = `
    SELECT
      o.OrderID, o.OrderNo, o.OrderDate, o.Status, o.TotalAmount, o.Note,
      COALESCE(c.CustomerName, 'Khách lẻ') AS CustomerName,
      COALESCE(t.TableNumber, 'Take-away') AS TableNumber,
      z.ZoneName,
      CASE WHEN o.TableID IS NULL THEN 'Takeaway' ELSE 'Dine-in' END AS OrderType,
      COALESCE(e.FullName, '—') AS WaiterName,
      (SELECT COUNT(*) FROM ORDER_LINE ol WHERE ol.OrderID = o.OrderID) AS LineCount,
      (SELECT COUNT(*) FROM ORDER_LINE ol WHERE ol.OrderID = o.OrderID AND ol.KitchenStatus='Served') AS ServedLines
    FROM ORDER_TICKET o
    LEFT JOIN CUSTOMER c ON c.CustomerID = o.CustomerID
    LEFT JOIN DINING_TABLE t ON t.TableID = o.TableID
    LEFT JOIN ZONE z ON z.ZoneID = t.ZoneID
    LEFT JOIN WAITER w ON w.EmployeeID = o.WaiterID
    LEFT JOIN EMPLOYEE e ON e.EmployeeID = w.EmployeeID
    ${whereClause}
    ORDER BY o.OrderDate DESC
    LIMIT ? OFFSET ?
  `;
  const [rows] = await db.query(sql, [...params, limit, offset]);

  const [countRows] = await db.query(
    `SELECT COUNT(*) AS total FROM ORDER_TICKET o ${whereClause}`,
    params
  );

  return {
    orders: rows,
    total: countRows[0].total,
    page: Number(page),
    limit: Number(limit),
    totalPages: Math.ceil(countRows[0].total / limit),
  };
}

// Đếm đơn theo trạng thái để hiển thị tab lọc
async function getStatusCounts() {
  const [rows] = await db.query(
    `SELECT Status, COUNT(*) AS Total FROM ORDER_TICKET GROUP BY Status`
  );
  const counts = { all: 0, Open: 0, Served: 0, Paid: 0, Cancelled: 0 };
  for (const row of rows) {
    counts[row.Status] = Number(row.Total) || 0;
    counts.all += Number(row.Total) || 0;
  }
  return counts;
}

// Chi tiết đơn hàng - JOIN nhiều bảng
async function getById(id) {
  const [orderRows] = await db.query(
    `SELECT o.*, c.CustomerName, c.Phone AS CustomerPhone, c.Birthday AS CustomerBirthday,
            c.LoyaltyPoints, c.TotalSpent, c.TierCode,
            COALESCE(mt.TierName, 'Đồng') AS TierName,
            COALESCE(mt.DiscountPercent, 0) AS TierDiscount,
            t.TableNumber, z.ZoneName,
            e.FullName AS WaiterName
     FROM ORDER_TICKET o
     LEFT JOIN CUSTOMER c ON c.CustomerID = o.CustomerID
     LEFT JOIN MEMBER_TIER mt ON mt.TierCode = c.TierCode
     LEFT JOIN DINING_TABLE t ON t.TableID = o.TableID
     LEFT JOIN ZONE z ON z.ZoneID = t.ZoneID
     LEFT JOIN WAITER w ON w.EmployeeID = o.WaiterID
     LEFT JOIN EMPLOYEE e ON e.EmployeeID = w.EmployeeID
     WHERE o.OrderID = ?`,
    [id]
  );
  if (orderRows.length === 0) return null;
  const order = orderRows[0];

  // Lấy order lines
  const [lineRows] = await db.query(
    `SELECT ol.*, mi.ItemCode, mi.ItemName, mi.Price AS CurrentPrice, mi.Station,
            COALESCE(cat.CategoryName, '—') AS CategoryName
     FROM ORDER_LINE ol
     JOIN MENU_ITEM mi ON mi.ItemID = ol.ItemID
     LEFT JOIN CATEGORY cat ON cat.CategoryID = mi.CategoryID
     WHERE ol.OrderID = ?
     ORDER BY ol.LineNo`,
    [id]
  );
  order.Lines = lineRows;

  // Lấy khuyến mãi đã áp dụng
  const [promoRows] = await db.query(
    `SELECT ap.*, p.PromoCode, p.PromoName, p.DiscountType, p.DiscountValue
     FROM APPLIES_PROMO ap
     JOIN PROMOTION p ON p.PromoID = ap.PromoID
     WHERE ap.OrderID = ?`,
    [id]
  );
  order.Promotions = promoRows;

  // Lấy hóa đơn (nếu có)
  const [invoiceRows] = await db.query(
    `SELECT i.*, e.FullName AS CashierName
     FROM INVOICE i
     JOIN CASHIER cs ON cs.EmployeeID = i.CashierID
     JOIN EMPLOYEE e ON e.EmployeeID = cs.EmployeeID
     WHERE i.OrderID = ?`,
    [id]
  );
  order.Invoice = invoiceRows[0] || null;

  return order;
}

// Tạo đơn mới + lines trong transaction
async function create({ CustomerID, TableID, WaiterID, Note, Lines }) {
  // Trigger trg_order_line_after_insert mới tự cộng TotalAmount. Nếu trigger
  // chưa được cài (cần quyền SUPER), ứng dụng cộng trong cùng transaction.
  const triggerTotals = await hasTrigger('trg_order_line_after_insert');

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    // Số đơn hiển thị: đếm theo ngày, tới 100 thì quay lại 1 (tránh tràn số)
    const [[seq]] = await conn.query(
      `SELECT COUNT(*) AS TodayCount
         FROM ORDER_TICKET WHERE DATE(OrderDate) = CURDATE()`
    );
    // Quay vòng 1..100: đơn thứ 101 trong ngày hiển thị lại số 1.
    const orderNo = (Number(seq.TodayCount) % 100) + 1;

    // Tạo order
    const [orderResult] = await conn.query(
      `INSERT INTO ORDER_TICKET (OrderNo, CustomerID, TableID, WaiterID, Status, TotalAmount, Note)
       VALUES (?, ?, ?, ?, 'Open', 0, ?)`,
      [orderNo, CustomerID || null, TableID || null, WaiterID || null, Note || null]
    );
    const orderId = orderResult.insertId;

    // Insert từng line (kèm ghi chú riêng của từng món)
    for (let i = 0; i < Lines.length; i++) {
      const line = Lines[i];
      await conn.query(
        `INSERT INTO ORDER_LINE (OrderID, LineNo, ItemID, Quantity, UnitPrice, Note)
         VALUES (?, ?, ?, ?, ?, ?)`,
        [orderId, i + 1, line.ItemID, line.Quantity, line.UnitPrice, line.Note || null]
      );
    }

    if (!triggerTotals) {
      await conn.query(
        `UPDATE ORDER_TICKET
            SET TotalAmount = (SELECT COALESCE(SUM(SubTotal), 0) FROM ORDER_LINE WHERE OrderID = ?)
          WHERE OrderID = ?`,
        [orderId, orderId]
      );
    }

    // Đơn tại bàn -> đánh dấu bàn đang có khách
    if (TableID) {
      await conn.query(
        `UPDATE DINING_TABLE SET Status='Occupied'
          WHERE TableID = ? AND Status = 'Available'`,
        [TableID]
      );
    }

    await conn.commit();
    return orderId;
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

// Cập nhật trạng thái đơn
async function updateStatus(id, status, note) {
  const [result] = await db.query(
    'UPDATE ORDER_TICKET SET Status = ?, Note = ? WHERE OrderID = ?',
    [status, note, id]
  );
  return result.affectedRows > 0;
}

// Danh sách khách hàng (cho dropdown)
async function getAllCustomers() {
  const [rows] = await db.query(
    `SELECT c.CustomerID, c.CustomerName, c.Phone, c.LoyaltyPoints, c.TotalSpent,
            COALESCE(t.TierName, 'Đồng') AS TierName
       FROM CUSTOMER c
       LEFT JOIN MEMBER_TIER t ON t.TierCode = c.TierCode
      WHERE c.Status = 'Active'
      ORDER BY c.CustomerName`
  );
  return rows;
}

// Danh sách bàn (cho dropdown)
async function getAllTables() {
  const [rows] = await db.query(
    `SELECT t.TableID, t.TableNumber, t.Capacity, z.ZoneName, t.Status
     FROM DINING_TABLE t JOIN ZONE z ON z.ZoneID = t.ZoneID
     ORDER BY z.ZoneName, t.TableNumber`
  );
  return rows;
}

// Danh sách waiter (cho dropdown)
async function getAllWaiters() {
  const [rows] = await db.query(
    `SELECT w.EmployeeID, e.FullName, w.ServiceArea
     FROM WAITER w JOIN EMPLOYEE e ON e.EmployeeID = w.EmployeeID
     WHERE e.Status='Active'
     ORDER BY e.FullName`
  );
  return rows;
}

// Danh sách món Available (cho dropdown khi tạo đơn)
async function getAvailableMenuItems() {
  const [rows] = await db.query(
    `SELECT mi.ItemID, mi.ItemCode, mi.ItemName, mi.Price, mi.Station,
            COALESCE(c.CategoryName, '—') AS CategoryName
       FROM MENU_ITEM mi
       LEFT JOIN CATEGORY c ON c.CategoryID = mi.CategoryID
      WHERE mi.Status = 'Available'
      ORDER BY mi.Station DESC, mi.ItemName`
  );
  return rows;
}

// ------------------------------------------------
// Cập nhật trạng thái bếp của 1 dòng món
// Pending -> Cooking -> Ready -> Served
// Khi mọi dòng đã Served, đơn chuyển sang 'Served' (chờ thanh toán).
// ------------------------------------------------
async function updateLineStatus(orderId, lineNo, status) {
  if (!LINE_STATUSES.includes(status)) throw new Error('Trạng thái món không hợp lệ');

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    const [result] = await conn.query(
      `UPDATE ORDER_LINE
          SET KitchenStatus = ?, StatusUpdatedAt = NOW()
        WHERE OrderID = ? AND LineNo = ?`,
      [status, orderId, lineNo]
    );
    if (result.affectedRows === 0) throw new Error('Dòng món không tồn tại');

    const [[stats]] = await conn.query(
      `SELECT COUNT(*) AS LineTotal,
              SUM(CASE WHEN KitchenStatus='Served' THEN 1 ELSE 0 END) AS ServedTotal
         FROM ORDER_LINE WHERE OrderID = ?`,
      [orderId]
    );
    if (Number(stats.LineTotal) > 0 && Number(stats.ServedTotal) === Number(stats.LineTotal)) {
      await conn.query(
        `UPDATE ORDER_TICKET SET Status='Served'
          WHERE OrderID = ? AND Status = 'Open'`,
        [orderId]
      );
    }

    await conn.commit();
    return true;
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

// ------------------------------------------------
// Trừ nguyên liệu theo công thức của từng món đã bán
// Chạy trong transaction thanh toán -> hoá đơn và tồn kho luôn khớp nhau.
// Tồn kho bị chặn ở 0 (GREATEST) để không vi phạm CHECK StockQuantity >= 0;
// phần thiếu được trả về để thu ngân biết nguyên liệu nào đã cạn.
// ------------------------------------------------
async function deductIngredients(conn, orderId) {
  const [rows] = await conn.query(
    `SELECT ri.IngredientID, ing.IngredientName, ing.Unit, ing.StockQuantity,
            SUM(ri.QuantityRequired * ol.Quantity) AS Needed
       FROM ORDER_LINE ol
       JOIN REQUIRES_INGREDIENT ri ON ri.ItemID = ol.ItemID
       JOIN INGREDIENT ing         ON ing.IngredientID = ri.IngredientID
      WHERE ol.OrderID = ?
      GROUP BY ri.IngredientID, ing.IngredientName, ing.Unit, ing.StockQuantity`,
    [orderId]
  );

  const shortfalls = [];
  for (const row of rows) {
    const needed = Number(row.Needed);
    const stock = Number(row.StockQuantity);
    if (needed > stock) {
      shortfalls.push({
        IngredientName: row.IngredientName,
        Unit: row.Unit,
        Needed: needed,
        Stock: stock,
        Missing: Math.round((needed - stock) * 1000) / 1000,
      });
    }
    await conn.query(
      `UPDATE INGREDIENT
          SET StockQuantity = GREATEST(StockQuantity - ?, 0), LastUpdated = NOW()
        WHERE IngredientID = ?`,
      [needed, row.IngredientID]
    );
  }
  return shortfalls;
}

// ------------------------------------------------
// Ưu đãi giảm giá: tối đa 2 mã trên 1 đơn.
// Mỗi mã phải đang Active, trong thời gian hiệu lực và đạt giá trị đơn tối thiểu.
// ------------------------------------------------
async function getAvailablePromotions(subTotal = 0) {
  const [rows] = await db.query(
    `SELECT PromoID, PromoCode, PromoName, Description, DiscountType, DiscountValue,
            MinOrderValue, MaxDiscount, EndDate
       FROM PROMOTION
      WHERE Status = 'Active'
        AND CURDATE() BETWEEN StartDate AND EndDate
      ORDER BY DiscountValue DESC, PromoCode`
  );
  return rows.map(p => ({
    ...p,
    Eligible: Number(subTotal) >= Number(p.MinOrderValue),
    MinOrderValue: Number(p.MinOrderValue),
    DiscountValue: Number(p.DiscountValue),
    MaxDiscount: p.MaxDiscount === null ? null : Number(p.MaxDiscount),
  }));
}

function promotionDiscount(promo, subTotal) {
  let discount = promo.DiscountType === 'Percent'
    ? subTotal * Number(promo.DiscountValue) / 100
    : Number(promo.DiscountValue);
  if (promo.MaxDiscount !== null && promo.MaxDiscount !== undefined) {
    discount = Math.min(discount, Number(promo.MaxDiscount));
  }
  return Math.max(0, Math.round(discount * 100) / 100);
}

async function applyPromotions(conn, orderId, codes, subTotal) {
  const clean = [...new Set(
    (Array.isArray(codes) ? codes : [codes])
      .map(c => String(c || '').trim().toUpperCase())
      .filter(Boolean)
  )];

  if (clean.length > 2) throw new Error('Mỗi đơn hàng chỉ được áp dụng tối đa 2 ưu đãi giảm giá');

  await conn.query('DELETE FROM APPLIES_PROMO WHERE OrderID = ?', [orderId]);
  if (clean.length === 0) return [];

  const applied = [];
  let remaining = Number(subTotal);

  for (const code of clean) {
    const [[promo]] = await conn.query(
      `SELECT PromoID, PromoCode, PromoName, DiscountType, DiscountValue, MinOrderValue, MaxDiscount
         FROM PROMOTION
        WHERE PromoCode = ? AND Status = 'Active'
          AND CURDATE() BETWEEN StartDate AND EndDate`,
      [code]
    );
    if (!promo) throw new Error(`Mã ưu đãi “${code}” không tồn tại hoặc đã hết hiệu lực`);
    if (Number(subTotal) < Number(promo.MinOrderValue)) {
      throw new Error(`Mã “${code}” chỉ áp dụng cho đơn từ ${Number(promo.MinOrderValue).toLocaleString('vi-VN')} ₫`);
    }

    const discount = Math.min(promotionDiscount(promo, Number(subTotal)), remaining);
    if (discount <= 0) continue;

    await conn.query(
      `INSERT INTO APPLIES_PROMO (OrderID, PromoID, DiscountAmount) VALUES (?, ?, ?)`,
      [orderId, promo.PromoID, discount]
    );
    remaining = Math.round((remaining - discount) * 100) / 100;
    applied.push({ code: promo.PromoCode, name: promo.PromoName, discount });
  }

  return applied;
}

// ------------------------------------------------
// Thanh toán: tạo INVOICE + (nếu đã thu tiền) chuyển đơn sang Paid + trả bàn
//   Cash     -> hoá đơn Paid ngay, trừ nguyên liệu, đơn hoàn tất
//   Transfer -> hoá đơn Unpaid kèm QR; khách chuyển xong thu ngân xác nhận
//               (confirmTransfer) thì đơn mới hoàn tất và mới trừ nguyên liệu
// Thuế VAT 10% giống dữ liệu mẫu; giảm giá lấy từ APPLIES_PROMO.
// ------------------------------------------------
async function checkout(orderId, cashierId, paymentMethod = 'Cash', promoCodes = []) {
  if (!PAYMENT_METHODS.includes(paymentMethod)) throw new Error('Phương thức thanh toán không hợp lệ');

  const triggerInvoiceNumber = await hasTrigger('trg_invoice_before_insert');
  const triggerPaidStatus = await hasTrigger('trg_invoice_after_insert');
  const paidNow = paymentMethod === 'Cash';

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    const [orderRows] = await conn.query(
      `SELECT OrderID, Status, TotalAmount, TableID, CustomerID, WaiterID
         FROM ORDER_TICKET WHERE OrderID = ? FOR UPDATE`,
      [orderId]
    );
    if (orderRows.length === 0) throw new Error('Đơn hàng không tồn tại');
    const order = orderRows[0];
    if (order.Status === 'Paid') throw new Error('Đơn hàng đã được thanh toán');
    if (order.Status === 'Cancelled') throw new Error('Đơn hàng đã bị huỷ');

    const [[lineStats]] = await conn.query(
      'SELECT COUNT(*) AS LineTotal FROM ORDER_LINE WHERE OrderID = ?',
      [orderId]
    );
    if (Number(lineStats.LineTotal) === 0) throw new Error('Đơn hàng chưa có món nào');

    const [existing] = await conn.query(
      `SELECT InvoiceID, InvoiceNumber, PaymentStatus FROM INVOICE WHERE OrderID = ?`,
      [orderId]
    );
    if (existing.length > 0) {
      if (existing[0].PaymentStatus === 'Unpaid') {
        throw new Error(`Đơn đã có hoá đơn ${existing[0].InvoiceNumber} đang chờ chuyển khoản — hãy xác nhận đã nhận tiền.`);
      }
      throw new Error('Đơn hàng đã có hoá đơn');
    }

    const subTotal = Number(order.TotalAmount);
    const appliedPromotions = await applyPromotions(conn, orderId, promoCodes, subTotal);

    const [[promo]] = await conn.query(
      'SELECT COALESCE(SUM(DiscountAmount),0) AS Discount FROM APPLIES_PROMO WHERE OrderID = ?',
      [orderId]
    );

    // ------------------------------------------------
    // Ưu đãi hội viên: giảm theo hạng + ưu đãi sinh nhật (5%)
    // Chỉ áp dụng khi đơn có gắn hội viên.
    // ------------------------------------------------
    let tierDiscount = 0;
    let birthdayDiscount = 0;
    let memberInfo = null;
    if (order.CustomerID) {
      const [[cust]] = await conn.query(
        `SELECT c.CustomerID, c.CustomerName, c.Birthday, c.TierCode,
                COALESCE(t.TierName, 'Đồng') AS TierName,
                COALESCE(t.DiscountPercent, 0) AS TierPercent
           FROM CUSTOMER c
           LEFT JOIN MEMBER_TIER t ON t.TierCode = c.TierCode
          WHERE c.CustomerID = ?`,
        [order.CustomerID]
      );
      if (cust) {
        memberInfo = cust;
        tierDiscount = Math.round(subTotal * Number(cust.TierPercent) / 100 * 100) / 100;
        let isBirthday = false;
        if (cust.Birthday) {
          const b = new Date(cust.Birthday);
          const today = new Date();
          isBirthday = b.getDate() === today.getDate() && b.getMonth() === today.getMonth();
        }
        if (isBirthday) {
          birthdayDiscount = Math.round(subTotal * 0.05 * 100) / 100;
        }
      }
    }

    const promoDiscount = Number(promo.Discount) || 0;
    const discount = Math.min(promoDiscount + tierDiscount + birthdayDiscount, subTotal);
    const tax = Math.round((subTotal - discount) * 0.10 * 100) / 100;
    const finalAmount = Math.round((subTotal - discount + tax) * 100) / 100;

    let invoiceNumber = null;
    if (!triggerInvoiceNumber) {
      const [[seq]] = await conn.query(
        'SELECT COUNT(*) + 1 AS N FROM INVOICE WHERE DATE(InvoiceDate) = CURDATE()'
      );
      invoiceNumber = 'INV' + datePart() + String(seq.N).padStart(3, '0');
    }

    const [invoiceResult] = await conn.query(
      `INSERT INTO INVOICE
         (InvoiceNumber, OrderID, CashierID, SubTotal, DiscountAmount, TaxAmount,
          FinalAmount, PaymentMethod, PaymentStatus)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        invoiceNumber, orderId, cashierId, subTotal, discount, tax, finalAmount,
        paymentMethod, paidNow ? 'Paid' : 'Unpaid',
      ]
    );

    // Trigger sinh InvoiceNumber có thể đã điền số hoá đơn -> đọc lại để thông báo đúng
    if (!invoiceNumber) {
      const [[invRow]] = await conn.query(
        'SELECT InvoiceNumber FROM INVOICE WHERE InvoiceID = ?',
        [invoiceResult.insertId]
      );
      invoiceNumber = invRow ? invRow.InvoiceNumber : null;
    }

    let shortfalls = [];
    let membership = null;
    if (paidNow) {
      // Trigger (nếu có) tự đổi trạng thái; vắng trigger thì ứng dụng làm
      if (!triggerPaidStatus) {
        await conn.query(`UPDATE ORDER_TICKET SET Status='Paid' WHERE OrderID = ?`, [orderId]);
      }
      if (order.TableID) {
        await conn.query(
          `UPDATE DINING_TABLE SET Status='Available'
            WHERE TableID = ? AND Status = 'Occupied'`,
          [order.TableID]
        );
      }
      shortfalls = await deductIngredients(conn, orderId);
      // Cộng chi tiêu + điểm + nâng hạng cho hội viên (nếu có)
      membership = await memberModel.applySpend(conn, order.CustomerID, finalAmount);
    }

    await conn.commit();
    return {
      invoiceId: invoiceResult.insertId,
      invoiceNumber,
      finalAmount,
      subTotal,
      discount,
      tax,
      paymentMethod,
      paymentStatus: paidNow ? 'Paid' : 'Unpaid',
      shortfalls,
      appliedPromotions,
      tierDiscount,
      birthdayDiscount,
      memberInfo,
      membership,
    };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

// ------------------------------------------------
// Xác nhận khách đã chuyển khoản: hoá đơn Unpaid -> Paid,
// đơn hoàn tất, trả bàn và trừ nguyên liệu (chỉ trừ đúng 1 lần).
// ------------------------------------------------
async function confirmTransfer(orderId, cashierId) {
  const triggerPaidStatus = await hasTrigger('trg_invoice_after_insert');

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    const [rows] = await conn.query(
      `SELECT i.InvoiceID, i.InvoiceNumber, i.PaymentStatus, i.PaymentMethod, i.FinalAmount,
              o.TableID, o.Status AS OrderStatus, o.CustomerID
         FROM INVOICE i
         JOIN ORDER_TICKET o ON o.OrderID = i.OrderID
        WHERE i.OrderID = ? FOR UPDATE`,
      [orderId]
    );
    if (rows.length === 0) throw new Error('Đơn hàng chưa có hoá đơn');
    const inv = rows[0];
    if (inv.PaymentMethod !== 'Transfer') throw new Error('Hoá đơn này không phải chuyển khoản');
    if (inv.PaymentStatus === 'Paid') throw new Error('Hoá đơn đã được xác nhận thanh toán');
    if (inv.OrderStatus === 'Cancelled') throw new Error('Đơn hàng đã bị huỷ');

    await conn.query(
      `UPDATE INVOICE SET PaymentStatus='Paid' WHERE InvoiceID = ? AND PaymentStatus='Unpaid'`,
      [inv.InvoiceID]
    );

    await conn.query(
      `UPDATE ORDER_TICKET SET Status='Paid' WHERE OrderID = ? AND Status <> 'Cancelled'`,
      [orderId]
    );

    if (inv.TableID) {
      await conn.query(
        `UPDATE DINING_TABLE SET Status='Available'
          WHERE TableID = ? AND Status = 'Occupied'`,
        [inv.TableID]
      );
    }

    const shortfalls = await deductIngredients(conn, orderId);
    const membership = await memberModel.applySpend(conn, inv.CustomerID, Number(inv.FinalAmount));

    await conn.commit();
    return {
      invoiceNumber: inv.InvoiceNumber,
      finalAmount: Number(inv.FinalAmount),
      shortfalls,
      triggerPaidStatus,
      cashierId,
      membership,
    };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

// ------------------------------------------------
// Dữ liệu in hoá đơn: hoá đơn + đơn + dòng món
// ------------------------------------------------
async function getInvoiceForOrder(orderId) {
  const [rows] = await db.query(
    `SELECT i.*, o.OrderDate, o.OrderNo, o.TableID, o.TotalAmount AS OrderTotal,
            o.CustomerID,
            COALESCE(t.TableNumber, 'Mang đi') AS TableNumber,
            z.ZoneName,
            COALESCE(c.CustomerName, 'Khách lẻ') AS CustomerName,
            c.Birthday AS CustomerBirthday, c.LoyaltyPoints, c.TotalSpent,
            COALESCE(mt.TierName, '') AS TierName,
            COALESCE(mt.DiscountPercent, 0) AS TierDiscount,
            CASE WHEN c.Birthday IS NOT NULL
                  AND DATE_FORMAT(c.Birthday, '%m-%d') = DATE_FORMAT(i.InvoiceDate, '%m-%d')
                 THEN 1 ELSE 0 END AS IsBirthdayInvoice,
            e.FullName AS CashierName
       FROM INVOICE i
       JOIN ORDER_TICKET o    ON o.OrderID = i.OrderID
       LEFT JOIN DINING_TABLE t ON t.TableID = o.TableID
       LEFT JOIN ZONE z         ON z.ZoneID = t.ZoneID
       LEFT JOIN CUSTOMER c     ON c.CustomerID = o.CustomerID
       LEFT JOIN MEMBER_TIER mt ON mt.TierCode = c.TierCode
       JOIN EMPLOYEE e          ON e.EmployeeID = i.CashierID
      WHERE i.OrderID = ?`,
    [orderId]
  );
  if (rows.length === 0) return null;
  const invoice = rows[0];

  const [lines] = await db.query(
    `SELECT ol.LineNo, ol.Quantity, ol.UnitPrice, ol.SubTotal, ol.Note,
            mi.ItemName, mi.ItemCode
       FROM ORDER_LINE ol
       JOIN MENU_ITEM mi ON mi.ItemID = ol.ItemID
      WHERE ol.OrderID = ?
      ORDER BY ol.LineNo`,
    [orderId]
  );
  invoice.Lines = lines;
  return invoice;
}

// ------------------------------------------------
// Huỷ đơn qua sp_cancel_order; trả bàn về Available
// ------------------------------------------------
async function cancelOrder(orderId, reason) {
  const conn = await db.getConnection();
  try {
    await conn.query('CALL sp_cancel_order(?, ?, @cancel_status)', [orderId, reason || null]);
    const [[out]] = await conn.query('SELECT @cancel_status AS StatusMessage');

    const [[order]] = await conn.query(
      'SELECT TableID, Status FROM ORDER_TICKET WHERE OrderID = ?',
      [orderId]
    );
    if (order && order.Status === 'Cancelled' && order.TableID) {
      await conn.query(
        `UPDATE DINING_TABLE SET Status='Available'
          WHERE TableID = ? AND Status = 'Occupied'`,
        [order.TableID]
      );
    }
    return out.StatusMessage;
  } finally {
    conn.release();
  }
}

// ------------------------------------------------
// Trạm của nhân viên đang đăng nhập (KITCHEN.KitchenStation).
// "Quầy bar" -> Bar, còn lại -> Kitchen.
// ------------------------------------------------
async function getStaffStation(employeeId) {
  const [rows] = await db.query(
    'SELECT KitchenStation FROM KITCHEN WHERE EmployeeID = ?',
    [employeeId]
  );
  if (rows.length === 0) return null;
  return /bar|pha ch/i.test(String(rows[0].KitchenStation)) ? 'Bar' : 'Kitchen';
}

// ------------------------------------------------
// Trạm chế biến của một dòng món (để chặn bếp nhận đồ uống
// và pha chế nhận món ăn)
// ------------------------------------------------
async function getLineStation(orderId, lineNo) {
  const [rows] = await db.query(
    `SELECT mi.Station, mi.ItemName, ol.KitchenStatus
       FROM ORDER_LINE ol
       JOIN MENU_ITEM mi ON mi.ItemID = ol.ItemID
      WHERE ol.OrderID = ? AND ol.LineNo = ?`,
    [orderId, lineNo]
  );
  return rows[0] || null;
}

// ------------------------------------------------
// Nhận đơn chưa chỉ định waiter.
// Dùng SELECT ... FOR UPDATE + điều kiện WaiterID IS NULL trong UPDATE
// nên hai nhân viên bấm cùng lúc cũng chỉ một người nhận được.
// ------------------------------------------------
async function claimOrder(orderId, waiterId) {
  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    const [rows] = await conn.query(
      'SELECT OrderID, WaiterID, Status FROM ORDER_TICKET WHERE OrderID = ? FOR UPDATE',
      [orderId]
    );
    if (rows.length === 0) throw new Error('Đơn hàng không tồn tại');
    const order = rows[0];
    if (order.Status === 'Paid') throw new Error('Đơn đã thanh toán, không cần nhận nữa');
    if (order.Status === 'Cancelled') throw new Error('Đơn đã bị huỷ');

    const [waiter] = await conn.query(
      `SELECT e.FullName FROM WAITER w JOIN EMPLOYEE e ON e.EmployeeID = w.EmployeeID
        WHERE w.EmployeeID = ? AND e.Status = 'Active'`,
      [waiterId]
    );
    if (waiter.length === 0) throw new Error('Chỉ nhân viên phục vụ mới nhận được đơn');

    if (order.WaiterID) {
      if (Number(order.WaiterID) === Number(waiterId)) {
        await conn.commit();
        return { alreadyMine: true };
      }
      const [[other]] = await conn.query(
        'SELECT FullName FROM EMPLOYEE WHERE EmployeeID = ?',
        [order.WaiterID]
      );
      throw new Error(
        `Đơn đã được ${other ? other.FullName : 'nhân viên khác'} nhận — không thể nhận tiếp.`
      );
    }

    const [result] = await conn.query(
      'UPDATE ORDER_TICKET SET WaiterID = ? WHERE OrderID = ? AND WaiterID IS NULL',
      [waiterId, orderId]
    );
    if (result.affectedRows === 0) {
      throw new Error('Đơn vừa được nhân viên khác nhận — vui lòng tải lại trang.');
    }

    await conn.commit();
    return { claimed: true };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

// ------------------------------------------------
// Dọn dữ liệu đơn cũ theo tháng (quản lý / chủ doanh nghiệp)
// Chỉ xoá đơn đã thanh toán hoặc đã huỷ — đơn đang mở luôn được giữ.
// ------------------------------------------------
async function previewPurge(month, year) {
  const [rows] = await db.query(
    `SELECT o.Status, COUNT(*) AS Total, COALESCE(SUM(o.TotalAmount), 0) AS Amount
       FROM ORDER_TICKET o
      WHERE MONTH(o.OrderDate) = ? AND YEAR(o.OrderDate) = ?
      GROUP BY o.Status`,
    [month, year]
  );
  const byStatus = { Open: 0, Served: 0, Paid: 0, Cancelled: 0 };
  let removable = 0;
  let amount = 0;
  let invoices = 0;
  for (const row of rows) {
    byStatus[row.Status] = Number(row.Total) || 0;
    if (row.Status === 'Paid' || row.Status === 'Cancelled') {
      removable += Number(row.Total) || 0;
      amount += Number(row.Amount) || 0;
    }
  }
  if (removable > 0) {
    const [[inv]] = await db.query(
      `SELECT COUNT(*) AS Total FROM INVOICE i
        JOIN ORDER_TICKET o ON o.OrderID = i.OrderID
       WHERE MONTH(o.OrderDate) = ? AND YEAR(o.OrderDate) = ?`,
      [month, year]
    );
    invoices = Number(inv.Total) || 0;
  }
  return { month, year, byStatus, removable, amount, invoices };
}

async function purgeOrders(month, year) {
  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    const [[before]] = await conn.query(
      `SELECT COUNT(*) AS Total FROM ORDER_TICKET
        WHERE MONTH(OrderDate) = ? AND YEAR(OrderDate) = ?
          AND Status IN ('Paid','Cancelled')`,
      [month, year]
    );
    const total = Number(before.Total) || 0;
    if (total === 0) {
      await conn.commit();
      return { deleted: 0, invoices: 0 };
    }

    const [[inv]] = await conn.query(
      `SELECT COUNT(*) AS Total FROM INVOICE i
        JOIN ORDER_TICKET o ON o.OrderID = i.OrderID
       WHERE MONTH(o.OrderDate) = ? AND YEAR(o.OrderDate) = ?`,
      [month, year]
    );

    // Xoá tường minh theo bảng con trước để không phụ thuộc thứ tự cascade
    await conn.query(
      `DELETE ap FROM APPLIES_PROMO ap
        JOIN ORDER_TICKET o ON o.OrderID = ap.OrderID
       WHERE MONTH(o.OrderDate) = ? AND YEAR(o.OrderDate) = ?
         AND o.Status IN ('Paid','Cancelled')`,
      [month, year]
    );
    await conn.query(
      `DELETE i FROM INVOICE i
        JOIN ORDER_TICKET o ON o.OrderID = i.OrderID
       WHERE MONTH(o.OrderDate) = ? AND YEAR(o.OrderDate) = ?
         AND o.Status IN ('Paid','Cancelled')`,
      [month, year]
    );
    await conn.query(
      `DELETE ol FROM ORDER_LINE ol
        JOIN ORDER_TICKET o ON o.OrderID = ol.OrderID
       WHERE MONTH(o.OrderDate) = ? AND YEAR(o.OrderDate) = ?
         AND o.Status IN ('Paid','Cancelled')`,
      [month, year]
    );
    const [result] = await conn.query(
      `DELETE FROM ORDER_TICKET
        WHERE MONTH(OrderDate) = ? AND YEAR(OrderDate) = ?
          AND Status IN ('Paid','Cancelled')`,
      [month, year]
    );

    await conn.commit();
    return { deleted: result.affectedRows, invoices: Number(inv.Total) || 0 };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

// Xoá một đơn đã đóng (đã thanh toán / đã huỷ)
async function deleteOrder(orderId) {
  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();
    const [rows] = await conn.query(
      'SELECT OrderID, OrderNo, Status, TableID FROM ORDER_TICKET WHERE OrderID = ? FOR UPDATE',
      [orderId]
    );
    if (rows.length === 0) throw new Error('Đơn hàng không tồn tại');
    const order = rows[0];
    if (order.Status === 'Open' || order.Status === 'Served') {
      throw new Error('Chỉ xoá được đơn đã thanh toán hoặc đã huỷ. Đơn đang phục vụ hãy huỷ trước.');
    }

    await conn.query('DELETE FROM APPLIES_PROMO WHERE OrderID = ?', [orderId]);
    await conn.query('DELETE FROM INVOICE WHERE OrderID = ?', [orderId]);
    await conn.query('DELETE FROM ORDER_LINE WHERE OrderID = ?', [orderId]);
    await conn.query('DELETE FROM ORDER_TICKET WHERE OrderID = ?', [orderId]);

    await conn.commit();
    return order;
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

module.exports = {
  getAll,
  getStatusCounts,
  getById,
  create,
  updateStatus,
  updateLineStatus,
  getLineStation,
  getStaffStation,
  claimOrder,
  previewPurge,
  purgeOrders,
  deleteOrder,
  checkout,
  confirmTransfer,
  getInvoiceForOrder,
  deductIngredients,
  cancelOrder,
  getAllCustomers,
  getAllTables,
  getAllWaiters,
  getAvailableMenuItems,
  getAvailablePromotions,
  applyPromotions,
  PAYMENT_METHODS,
  PAYMENT_LABELS,
  LINE_STATUSES,
};
