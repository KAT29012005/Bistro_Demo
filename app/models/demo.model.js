// ============================================================
// models/demo.model.js
// Công cụ demo cho Manager:
//   resetData()  -> xoá toàn bộ đơn/hóa đơn, trả bàn về trạng thái gốc,
//                   đưa tồn kho về số lượng trong dữ liệu mẫu ban đầu.
//   loadSample() -> reset rồi tạo sẵn các đơn đang phục vụ, đơn chờ
//                   chuyển khoản và hoá đơn tiền mặt để test nhiều lần.
// Chỉ đụng tới dữ liệu giao dịch (đơn, hoá đơn, tồn kho, trạng thái bàn);
// thực đơn, công thức, nhân sự và nhà cung cấp được giữ nguyên.
// ============================================================
const db = require('../config/db.config');
const { datePart } = require('../config/schema.util');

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

// Tồn kho gốc theo 03_insert_data.sql
const BASE_STOCK = [
  ['Cà phê rang', 50.00], ['Sữa đặc', 100.00], ['Sữa tươi', 80.00],
  ['Đường', 45.00], ['Đá viên', 200.00], ['Trà đen', 12.00],
  ['Trà xanh', 8.00], ['Trân châu trắng', 25.00], ['Bột cà phê Ý', 18.00],
  ['Thịt bò', 40.00], ['Thịt heo', 35.00], ['Cá hồi', 8.00],
  ['Rau xà lách', 18.00], ['Bánh mì baguette', 120.00], ['Trứng gà', 200.00],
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

async function loadSample() {
  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();
    await clearTransactionalData(conn);

    const [[waiter]] = await conn.query(
      `SELECT w.EmployeeID FROM WAITER w
         JOIN EMPLOYEE e ON e.EmployeeID = w.EmployeeID
        WHERE e.Status = 'Active' ORDER BY w.EmployeeID LIMIT 1`
    );
    const [[cashier]] = await conn.query(
      `SELECT c.EmployeeID FROM CASHIER c
         JOIN EMPLOYEE e ON e.EmployeeID = c.EmployeeID
        WHERE e.Status = 'Active' ORDER BY c.EmployeeID LIMIT 1`
    );
    if (!waiter || !cashier) throw new Error('Thiếu nhân viên phục vụ hoặc thu ngân để tạo dữ liệu mẫu');

    const [items] = await conn.query(
      `SELECT ItemID, ItemName, Price FROM MENU_ITEM
        WHERE Status = 'Available' ORDER BY ItemID LIMIT 12`
    );
    if (items.length < 6) throw new Error('Thực đơn chưa đủ món để tạo dữ liệu mẫu');
    const item = i => items[i % items.length];

    let orderSeq = 0;
    async function createOrder({ tableNumber, note, lines, status = 'Open' }) {
      const [[table]] = await conn.query(
        'SELECT TableID FROM DINING_TABLE WHERE TableNumber = ?',
        [tableNumber]
      );
      if (!table) throw new Error('Không tìm thấy bàn ' + tableNumber);

      orderSeq += 1;
      const [orderResult] = await conn.query(
        `INSERT INTO ORDER_TICKET (OrderNo, CustomerID, TableID, WaiterID, OrderDate, Status, TotalAmount, Note)
         VALUES (?, NULL, ?, ?, NOW(), ?, 0, ?)`,
        [orderSeq, table.TableID, waiter.EmployeeID, status, note || null]
      );
      const orderId = orderResult.insertId;

      let total = 0;
      for (let i = 0; i < lines.length; i++) {
        const line = lines[i];
        const menuItem = item(line.item);
        const qty = line.qty || 1;
        const price = Number(menuItem.Price);
        total += qty * price;
        await conn.query(
          `INSERT INTO ORDER_LINE
             (OrderID, LineNo, ItemID, Quantity, UnitPrice, Note, KitchenStatus, StatusUpdatedAt)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
          [
            orderId, i + 1, menuItem.ItemID, qty, price, line.note || null,
            line.status || 'Pending',
            line.status && line.status !== 'Pending' ? new Date() : null,
          ]
        );
      }

      await conn.query('UPDATE ORDER_TICKET SET TotalAmount = ? WHERE OrderID = ?', [total, orderId]);
      await conn.query(`UPDATE DINING_TABLE SET Status='Occupied' WHERE TableID = ?`, [table.TableID]);
      return { orderId, total };
    }

    async function createInvoice(orderId, method, paymentStatus, subTotal) {
      const tax = round2(subTotal * 0.10);
      const finalAmount = round2(subTotal + tax);
      const [[seq]] = await conn.query(
        'SELECT COUNT(*) + 1 AS N FROM INVOICE WHERE DATE(InvoiceDate) = CURDATE()'
      );
      const invoiceNumber = 'INV' + datePart() + String(seq.N).padStart(3, '0');
      await conn.query(
        `INSERT INTO INVOICE
           (InvoiceNumber, OrderID, CashierID, SubTotal, DiscountAmount, TaxAmount,
            FinalAmount, PaymentMethod, PaymentStatus)
         VALUES (?, ?, ?, ?, 0, ?, ?, ?, ?)`,
        [invoiceNumber, orderId, cashier.EmployeeID, subTotal, tax, finalAmount, method, paymentStatus]
      );
      return { invoiceNumber, finalAmount };
    }

    // 1. Bàn T02: đang dùng, 3 món chưa bê ra (chờ / đang nấu / đã xong)
    const orderA = await createOrder({
      tableNumber: 'T02',
      note: 'Khách hẹn 19h, 4 người',
      lines: [
        { item: 0, qty: 2, note: 'Ít đá', status: 'Pending' },
        { item: 2, qty: 1, status: 'Cooking' },
        { item: 5, qty: 1, status: 'Ready' },
      ],
    });

    // 2. Bàn G02: bếp đã báo xong 2 món, phục vụ cần bê ra
    const orderB = await createOrder({
      tableNumber: 'G02',
      note: 'Bàn sân vườn',
      lines: [
        { item: 1, qty: 2, status: 'Ready' },
        { item: 4, qty: 1, status: 'Ready' },
      ],
    });

    // 3. Bàn G03: đã phục vụ xong, hoá đơn chuyển khoản đang chờ khách trả
    const orderC = await createOrder({
      tableNumber: 'G03',
      status: 'Served',
      lines: [
        { item: 3, qty: 2, status: 'Served' },
        { item: 6, qty: 1, status: 'Served' },
      ],
    });
    const invoiceC = await createInvoice(orderC.orderId, 'Transfer', 'Unpaid', orderC.total);

    // 4. Bàn T07: đã thanh toán tiền mặt, bàn trả trống
    const orderD = await createOrder({
      tableNumber: 'T07',
      status: 'Paid',
      lines: [
        { item: 7, qty: 1, status: 'Served' },
        { item: 8, qty: 2, status: 'Served' },
      ],
    });
    const invoiceD = await createInvoice(orderD.orderId, 'Cash', 'Paid', orderD.total);

    await conn.query(
      `UPDATE DINING_TABLE SET Status='Available' WHERE TableNumber = 'T07'`
    );

    await conn.commit();
    return {
      orders: 4,
      waitingDishes: 4,
      transferInvoice: invoiceC.invoiceNumber,
      cashInvoice: invoiceD.invoiceNumber,
      tables: ['T02', 'G02', 'G03'],
    };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

module.exports = { loadSample, resetData };
