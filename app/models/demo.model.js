// ============================================================
// models/demo.model.js
// Công cụ demo cho Manager:
//   resetData()  -> xoá toàn bộ đơn/hóa đơn, trả bàn về trạng thái gốc,
//                   đưa tồn kho về số lượng trong dữ liệu mẫu ban đầu.
//   loadSample() -> reset rồi dựng lại một bộ dữ liệu dày và đa dạng:
//                   đơn đang phục vụ, đơn đã thu tiền mặt/chuyển khoản,
//                   đơn đã huỷ, đơn trải đều nhiều tháng, gắn hội viên,
//                   hoá đơn đủ trạng thái và phiếu nhập có dòng nguyên liệu.
// Chỉ đụng tới dữ liệu giao dịch (đơn, hoá đơn, tồn kho, trạng thái bàn);
// thực đơn, công thức, nhân sự và nhà cung cấp được giữ nguyên.
// ============================================================
const db = require('../config/db.config');
const { hasTrigger, datePart } = require('../config/schema.util');

// Trạng thái bàn gốc của dữ liệu mẫu
const BASE_TABLES = {
  T01: 'Available', T02: 'Available', T03: 'Available', T04: 'Reserved',
  T05: 'Available', T06: 'Available', T07: 'Available', T08: 'Available',
  T09: 'Maintenance', T10: 'Available', T11: 'Available', T12: 'Available',
  G01: 'Available', G02: 'Available', G03: 'Available', G04: 'Available', G05: 'Available',
  G06: 'Available', G07: 'Available',
  V01: 'Reserved', V02: 'Available', V03: 'Available',
  R01: 'Available', R02: 'Available', R03: 'Available', R04: 'Available', R05: 'Available',
  B01: 'Available', B02: 'Available', B03: 'Available', B04: 'Available',
};

// Tồn kho gốc theo 03_insert_data.sql (+ nguyên liệu của món Bún riêu)
const BASE_STOCK = [
  ['Cà phê rang', 50.00], ['Sữa đặc', 100.00], ['Sữa tươi', 80.00],
  ['Đường', 45.00], ['Đá viên', 200.00], ['Trà đen', 12.00],
  ['Trà xanh', 8.00], ['Trân châu trắng', 25.00], ['Bột cà phê Ý', 18.00],
  ['Thịt bò', 40.00], ['Thịt heo', 35.00], ['Cá hồi', 8.00],
  ['Rau xà lách', 18.00], ['Bánh mì baguette', 120.00], ['Trứng gà', 200.00],
  ['Bún tươi', 12.00], ['Cua đồng', 5.00], ['Cà chua', 8.00],
  ['Đậu hũ', 4.00], ['Mắm tôm', 2.00], ['Rau sống', 6.00],
];

async function clearTransactionalData(conn) {
  await conn.query('DELETE FROM APPLIES_PROMO');
  await conn.query('DELETE FROM INVOICE');
  await conn.query('DELETE FROM ORDER_LINE');
  await conn.query('DELETE FROM ORDER_TICKET');

  // Trả toàn bộ bàn về trạng thái gốc, xoá thông tin đặt bàn cũ
  await conn.query(
    `UPDATE DINING_TABLE
        SET Status = 'Available', BookingName = NULL, BookingPhone = NULL,
            BookingAt = NULL, BookingGuests = NULL, BookingNote = NULL`
  );
  for (const [number, status] of Object.entries(BASE_TABLES)) {
    await conn.query('UPDATE DINING_TABLE SET Status = ? WHERE TableNumber = ?', [status, number]);
  }

  // Đặt bàn mẫu để bấm vào bàn là thấy thông tin khách
  await conn.query(
    `UPDATE DINING_TABLE
        SET BookingName = 'Chị Thu Trang', BookingPhone = '0912 345 678',
            BookingAt = TIMESTAMP(CURDATE(), '19:30:00'), BookingGuests = Capacity,
            BookingNote = 'Bàn gần sân khấu, có trẻ em'
      WHERE TableNumber = 'T04'`
  );
  await conn.query(
    `UPDATE DINING_TABLE
        SET BookingName = 'Anh Quốc Bảo', BookingPhone = '0987 654 321',
            BookingAt = TIMESTAMP(CURDATE(), '20:00:00'), BookingGuests = Capacity,
            BookingNote = 'Tiệc sinh nhật 6 người, cần bánh kem'
      WHERE TableNumber = 'V01'`
  );
  for (const [name, qty] of BASE_STOCK) {
    await conn.query(
      'UPDATE INGREDIENT SET StockQuantity = ?, LastUpdated = NOW() WHERE IngredientName = ?',
      [qty, name]
    );
  }

  // Hội viên: xoá số chi tiêu/điểm cũ, sẽ tính lại từ hoá đơn mới
  await conn.query('UPDATE CUSTOMER SET TotalSpent = 0, LoyaltyPoints = 0, TierCode = ?', ['BRONZE']);
}

async function resetData() {
  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();
    await clearTransactionalData(conn);
    await conn.commit();
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

function round2(n) {
  return Math.round(n * 100) / 100;
}

// Bộ sinh số giả ngẫu nhiên cố định -> mỗi lần nạp dữ liệu cho kết quả giống nhau
function makeRandom(seedValue) {
  let seed = seedValue;
  return function next() {
    seed = (seed * 1103515245 + 12345) % 2147483648;
    return seed / 2147483648;
  };
}

function pick(list, rnd) {
  return list[Math.floor(rnd() * list.length) % list.length];
}

function formatDateTime(date) {
  const pad = n => String(n).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())} ` +
    `${pad(date.getHours())}:${pad(date.getMinutes())}:${pad(date.getSeconds())}`;
}

// Bổ sung dòng nguyên liệu cho phiếu nhập đang chờ mà dữ liệu gốc bỏ trống,
// để trang kho luôn hiện tên + số lượng nguyên liệu của mọi phiếu.
async function ensurePurchaseOrderLines(conn) {
  const [orphans] = await conn.query(
    `SELECT po.POID, po.POCode
       FROM PURCHASE_ORDER po
      WHERE po.Status IN ('Pending','Approved')
        AND NOT EXISTS (SELECT 1 FROM CONTAINS_INGREDIENT ci WHERE ci.POID = po.POID)`
  );
  if (orphans.length === 0) return 0;

  const [ings] = await conn.query(
    'SELECT IngredientID, UnitCost FROM INGREDIENT ORDER BY IngredientID'
  );
  if (ings.length === 0) return 0;

  let filled = 0;
  for (const po of orphans) {
    const start = po.POID % ings.length;
    for (let i = 0; i < 3; i++) {
      const ing = ings[(start + i * 5) % ings.length];
      const qty = 10 + ((po.POID * 7 + i * 13) % 40);
      const cost = Number(ing.UnitCost) || 10000;
      await conn.query(
        `INSERT INTO CONTAINS_INGREDIENT (POID, IngredientID, QuantityOrdered, UnitCost)
         VALUES (?, ?, ?, ?)`,
        [po.POID, ing.IngredientID, qty, cost]
      );
    }
    await conn.query(
      `UPDATE PURCHASE_ORDER po
          SET po.TotalAmount = (SELECT COALESCE(SUM(ci.SubTotal), 0)
                                  FROM CONTAINS_INGREDIENT ci WHERE ci.POID = po.POID)
        WHERE po.POID = ?`,
      [po.POID]
    );
    filled += 1;
  }
  return filled;
}

async function loadSample() {
  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();
    await clearTransactionalData(conn);

    const [waiters] = await conn.query(
      `SELECT w.EmployeeID FROM WAITER w
         JOIN EMPLOYEE e ON e.EmployeeID = w.EmployeeID
        WHERE e.Status = 'Active' ORDER BY w.EmployeeID`
    );
    const [cashiers] = await conn.query(
      `SELECT c.EmployeeID FROM CASHIER c
         JOIN EMPLOYEE e ON e.EmployeeID = c.EmployeeID
        WHERE e.Status = 'Active' ORDER BY c.EmployeeID`
    );
    const [items] = await conn.query(
      `SELECT ItemID, ItemName, Price FROM MENU_ITEM
        WHERE Status = 'Available' ORDER BY ItemID`
    );
    const [tables] = await conn.query(
      'SELECT TableID, TableNumber, Capacity FROM DINING_TABLE ORDER BY TableID'
    );
    const [customers] = await conn.query(
      "SELECT CustomerID FROM CUSTOMER WHERE Status = 'Active' ORDER BY CustomerID"
    );

    if (waiters.length === 0 || cashiers.length === 0) {
      throw new Error('Thiếu nhân viên phục vụ hoặc thu ngân để tạo dữ liệu mẫu');
    }
    if (items.length < 6) throw new Error('Thực đơn chưa đủ món để tạo dữ liệu mẫu');
    if (tables.length === 0) throw new Error('Chưa có bàn để tạo dữ liệu mẫu');

    const triggerInvoice = await hasTrigger('trg_invoice_before_insert');
    const rnd = makeRandom(20261208);

    // Bàn dùng được (bỏ bàn bảo trì)
    const usableTables = tables.filter(t => BASE_TABLES[t.TableNumber] !== 'Maintenance');
    const serviceTables = usableTables.filter(t => BASE_TABLES[t.TableNumber] === 'Available');

    let orderSeq = 0;
    const stats = { orders: 0, paid: 0, cancelled: 0, open: 0, served: 0, invoices: 0 };

    async function nextOrderNo() {
      orderSeq += 1;
      return orderSeq;
    }

    async function createOrder({ table, date, status = 'Open', customerId = null, waiterId, note, qtyBoost = 0 }) {
      const orderNo = await nextOrderNo();
      const [orderResult] = await conn.query(
        `INSERT INTO ORDER_TICKET (OrderNo, CustomerID, TableID, WaiterID, OrderDate, Status, TotalAmount, Note)
         VALUES (?, ?, ?, ?, ?, ?, 0, ?)`,
        [orderNo, customerId, table ? table.TableID : null, waiterId, formatDateTime(date), status, note || null]
      );
      const orderId = orderResult.insertId;

      const lineCount = 1 + Math.floor(rnd() * 4);
      let total = 0;
      for (let i = 0; i < lineCount; i++) {
        const menuItem = pick(items, rnd);
        const qty = 1 + Math.floor(rnd() * 3) + qtyBoost;
        const price = Number(menuItem.Price);
        total += qty * price;
        const lineStatus = status === 'Paid' ? 'Served'
          : status === 'Served' ? 'Served'
            : pick(['Pending', 'Cooking', 'Ready', 'Served'], rnd);
        await conn.query(
          `INSERT INTO ORDER_LINE
             (OrderID, LineNo, ItemID, Quantity, UnitPrice, Note, KitchenStatus, StatusUpdatedAt)
           VALUES (?, ?, ?, ?, ?, NULL, ?, ?)`,
          [orderId, i + 1, menuItem.ItemID, qty, price, lineStatus,
            lineStatus === 'Pending' ? null : formatDateTime(date)]
        );
      }
      // Trigger đã cộng TotalAmount; ghi lại cho chắc khi trigger không có
      await conn.query(
        `UPDATE ORDER_TICKET SET TotalAmount = (SELECT COALESCE(SUM(SubTotal),0)
                                                  FROM ORDER_LINE WHERE OrderID = ?)
          WHERE OrderID = ?`,
        [orderId, orderId]
      );

      stats.orders += 1;
      stats[status === 'Paid' ? 'paid' : status === 'Cancelled' ? 'cancelled'
        : status === 'Served' ? 'served' : 'open'] += 1;

      return { orderId, total };
    }

    async function createInvoice(orderId, method, paymentStatus, subTotal, date, cashierId) {
      const tax = round2(subTotal * 0.10);
      const finalAmount = round2(subTotal + tax);
      let invoiceNumber = null;
      if (!triggerInvoice) {
        const [[seq]] = await conn.query(
          'SELECT COUNT(*) + 1 AS N FROM INVOICE WHERE DATE(InvoiceDate) = DATE(?)',
          [formatDateTime(date)]
        );
        invoiceNumber = 'INV' + datePart(date) + String(seq.N).padStart(3, '0');
      }
      await conn.query(
        `INSERT INTO INVOICE
           (InvoiceNumber, OrderID, CashierID, InvoiceDate, SubTotal, DiscountAmount, TaxAmount,
            FinalAmount, PaymentMethod, PaymentStatus)
         VALUES (?, ?, ?, ?, ?, 0, ?, ?, ?, ?)`,
        [invoiceNumber, orderId, cashierId, formatDateTime(date), subTotal, tax, finalAmount, method, paymentStatus]
      );
      stats.invoices += 1;
      return finalAmount;
    }

    // ---------- 1. Đơn đang phục vụ hôm nay ----------
    const liveTables = serviceTables.slice(0, 4);
    const livePlans = [
      { status: 'Open', note: 'Khách hẹn 19h, 4 người' },
      { status: 'Open', note: 'Bàn sân vườn, có trẻ em' },
      { status: 'Served', note: 'Đã dùng xong, chờ thu tiền' },
    ];

    const unpaidOrders = [];
    for (let i = 0; i < livePlans.length; i++) {
      const table = liveTables[i];
      const date = new Date();
      date.setHours(11 + i, 20 + i * 5, 0, 0);
      const created = await createOrder({
        table,
        date,
        status: livePlans[i].status,
        customerId: customers.length ? customers[i % customers.length].CustomerID : null,
        waiterId: waiters[i % waiters.length].EmployeeID,
        note: livePlans[i].note,
      });
      await conn.query("UPDATE DINING_TABLE SET Status='Occupied' WHERE TableID = ?", [table.TableID]);
      if (livePlans[i].status === 'Served') unpaidOrders.push(created);
    }

    // Một hoá đơn chuyển khoản đang chờ khách trả (để thử nút "Xác nhận đã nhận tiền")
    const transferTarget = unpaidOrders[0];
    if (transferTarget) {
      const [[ord]] = await conn.query(
        'SELECT TotalAmount FROM ORDER_TICKET WHERE OrderID = ?',
        [transferTarget.orderId]
      );
      await createInvoice(
        transferTarget.orderId, 'Transfer', 'Unpaid',
        Number(ord.TotalAmount), new Date(), cashiers[0].EmployeeID
      );
    }

    // ---------- 2. Lịch sử 4 tháng: đơn đã thanh toán + đã huỷ ----------
    const historyDays = [1, 2, 3, 5, 7, 9, 12, 15, 18, 21, 24, 27, 30, 34, 38, 42, 46, 50, 55, 60, 65, 70, 75, 80, 85, 90, 95, 100, 105, 110];
    const methods = ['Cash', 'Cash', 'Card', 'Transfer', 'QR'];

    for (const daysAgo of historyDays) {
      const ordersThatDay = daysAgo <= 3 ? 3 : (daysAgo % 7 === 0 ? 2 : 1);
      for (let k = 0; k < ordersThatDay; k++) {
        const date = new Date();
        date.setDate(date.getDate() - daysAgo);
        date.setHours(10 + (k * 3) % 11, (k * 17) % 60, 0, 0);

        const table = pick(usableTables, rnd);
        const isCancelled = rnd() < 0.12;
        const customerId = customers.length && rnd() < 0.7
          ? pick(customers, rnd).CustomerID
          : null;

        const created = await createOrder({
          table,
          date,
          status: isCancelled ? 'Cancelled' : 'Paid',
          customerId,
          waiterId: pick(waiters, rnd).EmployeeID,
          note: pick([
            null, 'Khách quen, ưu tiên bàn gần cửa sổ',
            'Mang đi, khách lấy tại quầy', 'Có yêu cầu ít đá, ít đường',
            'Tiệc nhỏ 6 người', null,
          ], rnd),
        });

        if (isCancelled) {
          await conn.query(
            "UPDATE ORDER_TICKET SET Note = CONCAT(COALESCE(Note,''), ' · Huỷ: khách đổi ý') WHERE OrderID = ?",
            [created.orderId]
          );
          continue;
        }

        const [[ord]] = await conn.query(
          'SELECT TotalAmount FROM ORDER_TICKET WHERE OrderID = ?',
          [created.orderId]
        );
        const method = pick(methods, rnd);
        await createInvoice(
          created.orderId, method, 'Paid', Number(ord.TotalAmount), date, pick(cashiers, rnd).EmployeeID
        );
      }
    }

    // ---------- 2b. Vài hội viên chi tiêu lớn để đủ cả 4 hạng ----------
    // Mỗi người nhận 1 đơn "tiệc" có số lượng tính từ mức chi tiêu mục tiêu,
    // nhờ vậy dữ liệu mẫu luôn có đủ Đồng / Bạc / Vàng / Kim cương.
    async function spendSoFar(customerId) {
      const [[row]] = await conn.query(
        `SELECT COALESCE(SUM(i.FinalAmount), 0) AS Spent
           FROM INVOICE i
           JOIN ORDER_TICKET o ON o.OrderID = i.OrderID
          WHERE i.PaymentStatus = 'Paid' AND o.CustomerID = ?`,
        [customerId]
      );
      return Number(row.Spent) || 0;
    }

    const bigSpenders = [
      { index: 0, target: 6400000, days: 40, note: 'Tiệc công ty 40 khách — đặt trước' },
      { index: 1, target: 3200000, days: 55, note: 'Đặt tiệc gia đình, thanh toán chuyển khoản' },
      { index: 2, target: 1200000, days: 70, note: 'Khách quen đặt món mang về cho văn phòng' },
    ];
    const banquetItem = items.reduce((best, it) =>
      Math.abs(Number(it.Price) - 90000) < Math.abs(Number(best.Price) - 90000) ? it : best, items[0]);

    for (const plan of bigSpenders) {
      const customer = customers[plan.index % customers.length];
      if (!customer) continue;
      const spent = await spendSoFar(customer.CustomerID);
      const remaining = plan.target - spent;
      if (remaining <= 0) continue;

      const unitPrice = Number(banquetItem.Price) || 50000;
      const qty = Math.max(1, Math.round(remaining / (unitPrice * 1.1)));
      const date = new Date();
      date.setDate(date.getDate() - plan.days);
      date.setHours(19, 0, 0, 0);

      const [orderResult] = await conn.query(
        `INSERT INTO ORDER_TICKET (OrderNo, CustomerID, TableID, WaiterID, OrderDate, Status, TotalAmount, Note)
         VALUES (?, ?, ?, ?, ?, 'Paid', 0, ?)`,
        [
          await nextOrderNo(), customer.CustomerID,
          pick(usableTables, rnd).TableID, pick(waiters, rnd).EmployeeID,
          formatDateTime(date), plan.note,
        ]
      );
      const orderId = orderResult.insertId;
      await conn.query(
        `INSERT INTO ORDER_LINE (OrderID, LineNo, ItemID, Quantity, UnitPrice, KitchenStatus, StatusUpdatedAt)
         VALUES (?, 1, ?, ?, ?, 'Served', ?)`,
        [orderId, banquetItem.ItemID, qty, unitPrice, formatDateTime(date)]
      );
      const [[ord]] = await conn.query(
        'SELECT TotalAmount FROM ORDER_TICKET WHERE OrderID = ?',
        [orderId]
      );
      stats.orders += 1;
      stats.paid += 1;
      await createInvoice(
        orderId, 'Transfer', 'Paid', Number(ord.TotalAmount), date, cashiers[0].EmployeeID
      );
    }

    // ---------- 3. Phiếu nhập: bù dòng nguyên liệu còn thiếu ----------
    const filledPOs = await ensurePurchaseOrderLines(conn);

    // ---------- 4. Đồng bộ chi tiêu / điểm / hạng hội viên từ hoá đơn ----------
    await conn.query(
      `UPDATE CUSTOMER c
         LEFT JOIN (
           SELECT o.CustomerID, SUM(i.FinalAmount) AS Spent
             FROM INVOICE i
             JOIN ORDER_TICKET o ON o.OrderID = i.OrderID
            WHERE i.PaymentStatus = 'Paid' AND o.CustomerID IS NOT NULL
            GROUP BY o.CustomerID
         ) s ON s.CustomerID = c.CustomerID
          SET c.TotalSpent = COALESCE(s.Spent, 0)`
    );
    await conn.query(
      `UPDATE CUSTOMER c
          SET c.TierCode = COALESCE((
                SELECT t.TierCode FROM MEMBER_TIER t
                 WHERE t.MinSpend <= c.TotalSpent
                 ORDER BY t.MinSpend DESC LIMIT 1
              ), 'BRONZE'),
              c.LoyaltyPoints = FLOOR(c.TotalSpent / 10000)`
    );

    const [[memberStats]] = await conn.query(
      `SELECT COUNT(*) AS Members,
              SUM(CASE WHEN TierCode <> 'BRONZE' THEN 1 ELSE 0 END) AS Upgraded
         FROM CUSTOMER WHERE Status = 'Active'`
    );

    await conn.commit();
    return {
      orders: stats.orders,
      paid: stats.paid,
      cancelled: stats.cancelled,
      open: stats.open,
      served: stats.served,
      invoices: stats.invoices,
      members: Number(memberStats.Members) || 0,
      upgradedMembers: Number(memberStats.Upgraded) || 0,
      purchaseOrders: filledPOs,
    };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

module.exports = { loadSample, resetData };
