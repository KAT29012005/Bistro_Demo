// ============================================================
// models/table.model.js
// Sơ đồ bàn theo từng khu vực (ZONE):
//   - Bàn đang sử dụng  -> In Used   (có đơn đang mở / bàn đang Occupied)
//   - Bàn trống         -> Free Slot
//   - Bàn đặt trước     -> Reserved  (kèm khách, giờ, số khách)
//   - Bàn bảo trì       -> Maintenance
//   - Bàn còn món chưa bê ra -> hiển thị ly nước + số món chờ
// Chỉ tính đơn trong 24 giờ để không lẫn đơn lịch sử của ngày cũ.
// ============================================================
const db = require('../config/db.config');

// Mỗi khu vực có một "bối cảnh" riêng. Chỉ Main Hall có sân khấu.
const ZONE_LAYOUTS = {
  'Main Hall': 'stage',
  'Garden Zone': 'garden',
  'VIP Room': 'vip',
  'Terrace': 'terrace',
  'Bar Counter': 'bar',
};

const TABLE_SELECT = `
  SELECT
    t.TableID, t.TableNumber, t.Capacity, t.Status, t.ZoneID,
    t.BookingName, t.BookingPhone, t.BookingAt, t.BookingGuests, t.BookingNote,
    o.OrderID AS ActiveOrderID, o.OrderNo, o.Status AS OrderStatus, o.Note AS OrderNote,
    o.OrderDate,
    TIMESTAMPDIFF(MINUTE, o.OrderDate, NOW()) AS ElapsedMinutes,
    COALESCE(c.CustomerName, 'Khách lẻ') AS CustomerName,
    c.Phone AS CustomerPhone,
    w.FullName AS WaiterName,
    COALESCE(l.LineTotal, 0)    AS LineTotal,
    COALESCE(l.PendingTotal, 0) AS PendingLines,
    COALESCE(l.ServedTotal, 0)  AS ServedLines,
    COALESCE(o.TotalAmount, 0)  AS OrderTotal
  FROM DINING_TABLE t
  LEFT JOIN ORDER_TICKET o ON o.OrderID = (
    SELECT o2.OrderID
      FROM ORDER_TICKET o2
     WHERE o2.TableID = t.TableID
       AND o2.Status IN ('Open','Served')
       AND o2.OrderDate >= (NOW() - INTERVAL 24 HOUR)
     ORDER BY o2.OrderDate DESC
     LIMIT 1
  )
  LEFT JOIN CUSTOMER c ON c.CustomerID = o.CustomerID
  LEFT JOIN WAITER wt ON wt.EmployeeID = o.WaiterID
  LEFT JOIN EMPLOYEE w ON w.EmployeeID = wt.EmployeeID
  LEFT JOIN (
    SELECT OrderID,
           COUNT(*) AS LineTotal,
           SUM(CASE WHEN KitchenStatus <> 'Served' THEN 1 ELSE 0 END) AS PendingTotal,
           SUM(CASE WHEN KitchenStatus = 'Served'  THEN 1 ELSE 0 END) AS ServedTotal
      FROM ORDER_LINE
     GROUP BY OrderID
  ) l ON l.OrderID = o.OrderID
`;

function decorate(row) {
  const inUse = Boolean(row.ActiveOrderID) || row.Status === 'Occupied';
  let displayStatus = 'Available';
  if (inUse) displayStatus = 'Occupied';
  else if (row.Status === 'Reserved' || row.BookingName) displayStatus = 'Reserved';
  else if (row.Status === 'Maintenance') displayStatus = 'Maintenance';

  return {
    ...row,
    DisplayStatus: displayStatus,
    PendingLines: Number(row.PendingLines) || 0,
    ServedLines: Number(row.ServedLines) || 0,
    LineTotal: Number(row.LineTotal) || 0,
    OrderTotal: Number(row.OrderTotal) || 0,
    HasBooking: Boolean(row.BookingName || row.BookingAt),
  };
}

async function getFloorPlan() {
  const [zones] = await db.query(
    `SELECT ZoneID, ZoneName, Description, Capacity, Status
       FROM ZONE
      ORDER BY ZoneID`
  );

  const [tables] = await db.query(`${TABLE_SELECT} ORDER BY t.ZoneID, t.TableNumber`);

  const byZone = new Map();
  for (const zone of zones) {
    byZone.set(zone.ZoneID, {
      ...zone,
      Layout: ZONE_LAYOUTS[zone.ZoneName] || 'generic',
      Tables: [],
      Stats: { occupied: 0, available: 0, reserved: 0, maintenance: 0, waiting: 0, seats: 0 },
    });
  }

  for (const raw of tables) {
    const table = decorate(raw);
    const zone = byZone.get(raw.ZoneID);
    if (!zone) continue;
    zone.Tables.push(table);
    zone.Stats[table.DisplayStatus.toLowerCase()] += 1;
    zone.Stats.waiting += table.PendingLines;
    zone.Stats.seats += Number(table.Capacity) || 0;
  }

  const totals = {
    tables: 0, occupied: 0, available: 0, reserved: 0, maintenance: 0, waiting: 0, seats: 0, zones: 0,
  };
  for (const zone of byZone.values()) {
    totals.tables += zone.Tables.length;
    totals.occupied += zone.Stats.occupied;
    totals.available += zone.Stats.available;
    totals.reserved += zone.Stats.reserved;
    totals.maintenance += zone.Stats.maintenance;
    totals.waiting += zone.Stats.waiting;
    totals.seats += zone.Stats.seats;
    if (zone.Tables.length > 0) totals.zones += 1;
  }

  return { zones: [...byZone.values()], totals };
}

async function getTableDetail(id) {
  const [rows] = await db.query(`${TABLE_SELECT} WHERE t.TableID = ?`, [id]);
  return rows.length ? decorate(rows[0]) : null;
}

function validateTable({ TableNumber, Capacity }) {
  const errors = [];
  if (TableNumber && !/^[A-Za-z0-9-]{1,10}$/.test(TableNumber)) {
    errors.push('Mã bàn chỉ gồm chữ, số hoặc dấu gạch (tối đa 10 ký tự)');
  }
  const cap = Number(Capacity);
  if (!Number.isInteger(cap) || cap < 1 || cap > 20) {
    errors.push('Số ghế phải là số nguyên từ 1 đến 20');
  }
  return errors;
}

// Sinh số bàn kế tiếp theo tiền tố của khu vực: T13, G08, V04...
async function nextTableNumber(conn, zoneId) {
  const [rows] = await conn.query(
    `SELECT TableNumber FROM DINING_TABLE WHERE ZoneID = ?`,
    [zoneId]
  );
  let prefix = 'X';
  let max = 0;
  for (const row of rows) {
    const match = String(row.TableNumber).match(/^([A-Za-z]+)(\d+)$/);
    if (!match) continue;
    prefix = match[1].toUpperCase();
    max = Math.max(max, Number(match[2]));
  }
  return prefix + String(max + 1).padStart(2, '0');
}

async function createTable({ ZoneID, TableNumber, Capacity }) {
  const errors = validateTable({ TableNumber, Capacity });
  if (!ZoneID) errors.push('Vui lòng chọn khu vực');
  if (errors.length) {
    const err = new Error(errors.join('; '));
    err.validation = errors;
    throw err;
  }

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();
    const [zone] = await conn.query('SELECT ZoneID FROM ZONE WHERE ZoneID = ?', [ZoneID]);
    if (zone.length === 0) throw new Error('Khu vực không tồn tại');

    let number = (TableNumber || '').trim().toUpperCase();
    if (!number) number = await nextTableNumber(conn, ZoneID);

    const [dup] = await conn.query(
      'SELECT TableID FROM DINING_TABLE WHERE TableNumber = ?',
      [number]
    );
    if (dup.length) throw new Error(`Mã bàn ${number} đã tồn tại`);

    const [result] = await conn.query(
      `INSERT INTO DINING_TABLE (TableNumber, ZoneID, Capacity, Status)
       VALUES (?, ?, ?, 'Available')`,
      [number, Number(ZoneID), Number(Capacity)]
    );

    await conn.commit();
    return { id: result.insertId, number };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

async function bookTable(id, { name, phone, at, guests, note }) {
  const errors = [];
  if (!name || name.trim().length < 2) errors.push('Tên khách đặt bàn phải từ 2 ký tự');
  if (phone && !/^[0-9+\-\s().]{8,15}$/.test(phone)) errors.push('Số điện thoại không hợp lệ');
  if (!at || isNaN(new Date(at).getTime())) errors.push('Giờ đặt bàn không hợp lệ');
  if (errors.length) {
    const err = new Error(errors.join('; '));
    err.validation = errors;
    throw err;
  }

  const table = await getTableDetail(id);
  if (!table) throw new Error('Bàn không tồn tại');
  if (table.DisplayStatus === 'Occupied') throw new Error('Bàn đang có khách, không thể đặt trước');
  if (table.DisplayStatus === 'Maintenance') throw new Error('Bàn đang bảo trì');

  const guestCount = Number(guests) || Number(table.Capacity);
  if (!Number.isInteger(guestCount) || guestCount < 1) {
    throw new Error('Số lượng khách không hợp lệ');
  }
  // Quá sức chứa: từ chối và hướng khách sang bàn lớn hơn
  if (guestCount > Number(table.Capacity)) {
    throw new Error(
      `Quá nhiều khách hàng, vui lòng đổi sang bàn khác nhiều chỗ ngồi hơn ` +
      `(bàn ${table.TableNumber} chỉ có ${table.Capacity} ghế, khách đặt ${guestCount} người).`
    );
  }

  await db.query(
    `UPDATE DINING_TABLE
        SET Status = 'Reserved',
            BookingName = ?, BookingPhone = ?, BookingAt = ?, BookingGuests = ?, BookingNote = ?
      WHERE TableID = ?`,
    [name.trim(), (phone || '').trim() || null, new Date(at), guestCount, (note || '').trim() || null, id]
  );

  return table.TableNumber;
}

async function releaseTable(id) {
  const table = await getTableDetail(id);
  if (!table) throw new Error('Bàn không tồn tại');
  if (table.DisplayStatus === 'Occupied') throw new Error('Bàn đang có khách — hãy thanh toán đơn trước');

  await db.query(
    `UPDATE DINING_TABLE
        SET Status = 'Available',
            BookingName = NULL, BookingPhone = NULL, BookingAt = NULL,
            BookingGuests = NULL, BookingNote = NULL
      WHERE TableID = ?`,
    [id]
  );
  return table.TableNumber;
}

// ------------------------------------------------
// Các món còn chờ phục vụ của 1 bàn (nút "Xem món đang chờ")
// ------------------------------------------------
async function getPendingLines(tableId) {
  const [rows] = await db.query(
    `SELECT ol.OrderID, ol.LineNo, ol.Quantity, ol.KitchenStatus, ol.Note,
            ol.StatusUpdatedAt, mi.ItemCode, mi.ItemName, mi.Station,
            COALESCE(cat.CategoryName, '—') AS CategoryName,
            TIMESTAMPDIFF(MINUTE, o.OrderDate, NOW()) AS ElapsedMinutes
       FROM ORDER_TICKET o
       JOIN ORDER_LINE ol ON ol.OrderID = o.OrderID
       JOIN MENU_ITEM mi  ON mi.ItemID = ol.ItemID
       LEFT JOIN CATEGORY cat ON cat.CategoryID = mi.CategoryID
      WHERE o.TableID = ?
        AND o.Status IN ('Open','Served')
        AND o.OrderDate >= (NOW() - INTERVAL 24 HOUR)
        AND ol.KitchenStatus <> 'Served'
      ORDER BY o.OrderDate, ol.LineNo`,
    [tableId]
  );

  const [[table]] = await db.query(
    'SELECT TableNumber FROM DINING_TABLE WHERE TableID = ?',
    [tableId]
  );

  return {
    tableNumber: table ? table.TableNumber : '—',
    lines: rows.map(r => ({
      ...r,
      Quantity: Number(r.Quantity) || 0,
      ElapsedMinutes: Number(r.ElapsedMinutes) || 0,
      StationLabel: r.Station === 'Bar' ? 'Pha chế' : 'Bếp',
    })),
  };
}

// ------------------------------------------------
// Xoá bàn: chặn khi bàn đang có khách / còn đơn mở,
// hoặc đang được đặt trước (phải trả bàn trước).
// ------------------------------------------------
async function deleteTable(id) {
  const table = await getTableDetail(id);
  if (!table) throw new Error('Bàn không tồn tại');
  if (table.DisplayStatus === 'Occupied') {
    throw new Error('Bàn đang có khách — hãy thanh toán và trả bàn trước khi xoá.');
  }
  if (table.DisplayStatus === 'Reserved') {
    throw new Error('Bàn đang có khách đặt trước — hãy trả bàn trước khi xoá.');
  }

  const [[open]] = await db.query(
    `SELECT COUNT(*) AS Total FROM ORDER_TICKET
      WHERE TableID = ? AND Status IN ('Open','Served')`,
    [id]
  );
  if (Number(open.Total) > 0) {
    throw new Error(`Bàn còn ${open.Total} đơn chưa thanh toán — không thể xoá.`);
  }

  await db.query('DELETE FROM DINING_TABLE WHERE TableID = ?', [id]);
  return table.TableNumber;
}

module.exports = {
  getFloorPlan,
  getTableDetail,
  createTable,
  bookTable,
  releaseTable,
  deleteTable,
  getPendingLines,
  validateTable,
  ZONE_LAYOUTS,
};
