// ============================================================
// models/dashboard.model.js
// Dữ liệu riêng cho từng vai trò — Waiter / Cashier / Manager
// Ba bộ truy vấn tách biệt, không dùng chung số liệu:
//   Waiter  : đơn đang phục vụ + trạng thái món trong bếp + thời gian chờ
//   Cashier : đơn chờ thanh toán + tồn kho + doanh thu ca của chính mình
//   Manager : doanh thu ngày/tháng/năm + nhân sự + tồn kho + đơn đang mở
// ============================================================
const db = require('../config/db.config');

// Đơn còn phục vụ: đang mở hoặc đã bê hết món nhưng chưa thanh toán.
// Giới hạn 24 giờ để bảng không lẫn các đơn lịch sử của ngày cũ.
const ACTIVE_ORDER_WHERE = `
  o.Status IN ('Open','Served')
  AND o.OrderDate >= (NOW() - INTERVAL 24 HOUR)
`;

// Lấy đơn đang phục vụ kèm toàn bộ dòng món + trạng thái bếp
async function getActiveOrders({ waiterId = null } = {}) {
  const params = [];
  let waiterFilter = '';
  if (waiterId) {
    waiterFilter = ' AND (o.WaiterID = ? OR o.WaiterID IS NULL)';
    params.push(waiterId);
  }

  const [orders] = await db.query(
    `SELECT
        o.OrderID, o.OrderDate, o.Status, o.Note, o.TotalAmount, o.TableID, o.WaiterID,
        COALESCE(t.TableNumber, '—') AS TableNumber,
        COALESCE(z.ZoneName, '—')     AS ZoneName,
        CASE WHEN o.TableID IS NULL THEN 'Takeaway' ELSE 'Dine-in' END AS OrderType,
        TIMESTAMPDIFF(MINUTE, o.OrderDate, NOW()) AS ElapsedMinutes,
        COALESCE(e.FullName, 'Chưa gán') AS WaiterName,
        COALESCE(c.CustomerName, 'Khách lẻ') AS CustomerName,
        (SELECT i.PaymentStatus FROM INVOICE i WHERE i.OrderID = o.OrderID LIMIT 1) AS InvoiceStatus,
        (SELECT i.PaymentMethod FROM INVOICE i WHERE i.OrderID = o.OrderID LIMIT 1) AS InvoiceMethod
       FROM ORDER_TICKET o
       LEFT JOIN DINING_TABLE t ON t.TableID = o.TableID
       LEFT JOIN ZONE z         ON z.ZoneID  = t.ZoneID
       LEFT JOIN WAITER w       ON w.EmployeeID = o.WaiterID
       LEFT JOIN EMPLOYEE e     ON e.EmployeeID = w.EmployeeID
       LEFT JOIN CUSTOMER c     ON c.CustomerID = o.CustomerID
      WHERE ${ACTIVE_ORDER_WHERE}${waiterFilter}
      ORDER BY o.OrderDate ASC`,
    params
  );

  if (orders.length === 0) return [];

  const ids = orders.map(o => o.OrderID);
  const [lines] = await db.query(
    `SELECT
        ol.OrderID, ol.LineNo, ol.Quantity, ol.UnitPrice, ol.SubTotal, ol.Note,
        ol.KitchenStatus, ol.StatusUpdatedAt,
        mi.ItemCode, mi.ItemName, mi.Station,
        COALESCE(cat.CategoryName, '—') AS CategoryName
       FROM ORDER_LINE ol
       JOIN MENU_ITEM mi       ON mi.ItemID = ol.ItemID
       LEFT JOIN CATEGORY cat  ON cat.CategoryID = mi.CategoryID
      WHERE ol.OrderID IN (?)
      ORDER BY ol.OrderID, ol.LineNo`,
    [ids]
  );

  const byOrder = new Map();
  for (const line of lines) {
    if (!byOrder.has(line.OrderID)) byOrder.set(line.OrderID, []);
    byOrder.get(line.OrderID).push(line);
  }

  return orders.map(order => {
    const orderLines = byOrder.get(order.OrderID) || [];
    const count = status => orderLines.filter(l => l.KitchenStatus === status).length;
    const served = count('Served');

    return {
      ...order,
      Lines: orderLines,
      TotalLines: orderLines.length,
      ServedLines: served,
      MissingLines: orderLines.length - served,
      PendingLines: count('Pending'),
      CookingLines: count('Cooking'),
      ReadyLines: count('Ready'),
      AllServed: orderLines.length > 0 && served === orderLines.length,
      ProgressPercent: orderLines.length > 0
        ? Math.round((served / orderLines.length) * 100)
        : 0,
    };
  });
}

// Tồn kho đầy đủ cho Cashier (chỉ xem) và Manager (xem + nhập hàng)
async function getStockSnapshot() {
  const [rows] = await db.query(
    `SELECT
        ing.IngredientID, ing.IngredientName, ing.Unit,
        ing.StockQuantity, ing.MinStockLevel, ing.UnitCost, ing.LastUpdated,
        COALESCE(sup.SupplierName, 'Chưa gán') AS SupplierName,
        CASE
          WHEN ing.StockQuantity < ing.MinStockLevel THEN 'CRITICAL'
          WHEN ing.StockQuantity < ing.MinStockLevel * 1.5 THEN 'WARNING'
          ELSE 'OK'
        END AS StockStatus
       FROM INGREDIENT ing
       LEFT JOIN SUPPLIER sup ON sup.SupplierID = ing.SupplierID
      ORDER BY
        CASE
          WHEN ing.StockQuantity < ing.MinStockLevel THEN 0
          WHEN ing.StockQuantity < ing.MinStockLevel * 1.5 THEN 1
          ELSE 2
        END,
        ing.IngredientName`
  );
  return rows;
}

// Doanh thu do chính thu ngân đang đăng nhập thu trong ngày
async function getCashierToday(cashierId) {
  const [rows] = await db.query(
    `SELECT
        COALESCE(SUM(CASE WHEN PaymentStatus = 'Paid' THEN 1 ELSE 0 END), 0) AS InvoiceCount,
        COALESCE(SUM(CASE WHEN PaymentStatus = 'Paid' THEN FinalAmount ELSE 0 END), 0) AS TotalCollected,
        COALESCE(SUM(CASE WHEN PaymentStatus = 'Paid' AND PaymentMethod = 'Cash' THEN FinalAmount ELSE 0 END), 0) AS CashCollected,
        COALESCE(SUM(CASE WHEN PaymentStatus = 'Paid' AND PaymentMethod = 'Transfer' THEN FinalAmount ELSE 0 END), 0) AS TransferCollected,
        COALESCE(SUM(CASE WHEN PaymentStatus = 'Unpaid' THEN FinalAmount ELSE 0 END), 0) AS PendingTransfer,
        COALESCE(SUM(CASE WHEN PaymentStatus = 'Unpaid' THEN 1 ELSE 0 END), 0) AS PendingCount
       FROM INVOICE
      WHERE CashierID = ? AND DATE(InvoiceDate) = CURDATE()`,
    [cashierId]
  );
  return rows[0];
}

// Hoá đơn chuyển khoản đang chờ khách thanh toán
async function getUnpaidInvoices() {
  const [rows] = await db.query(
    `SELECT i.InvoiceID, i.InvoiceNumber, i.InvoiceDate, i.FinalAmount,
            i.PaymentMethod, i.PaymentStatus, i.OrderID,
            COALESCE(t.TableNumber, 'Mang đi') AS TableNumber,
            COALESCE(z.ZoneName, '—') AS ZoneName,
            e.FullName AS CashierName,
            TIMESTAMPDIFF(MINUTE, i.InvoiceDate, NOW()) AS WaitingMinutes
       FROM INVOICE i
       JOIN ORDER_TICKET o     ON o.OrderID = i.OrderID
       LEFT JOIN DINING_TABLE t ON t.TableID = o.TableID
       LEFT JOIN ZONE z         ON z.ZoneID = t.ZoneID
       JOIN CASHIER cs          ON cs.EmployeeID = i.CashierID
       JOIN EMPLOYEE e          ON e.EmployeeID = cs.EmployeeID
      WHERE i.PaymentStatus = 'Unpaid'
      ORDER BY i.InvoiceDate ASC`
  );
  return rows;
}

// Tổng quan cho Manager: doanh thu ngày/tháng/năm, vận hành, nhân sự
async function getManagerOverview() {
  const [rows] = await db.query(
    `SELECT
        (SELECT COALESCE(SUM(FinalAmount),0) FROM INVOICE
          WHERE PaymentStatus='Paid' AND DATE(InvoiceDate)=CURDATE()) AS RevenueToday,
        (SELECT COUNT(*) FROM INVOICE
          WHERE PaymentStatus='Paid' AND DATE(InvoiceDate)=CURDATE()) AS InvoicesToday,
        (SELECT COALESCE(SUM(FinalAmount),0) FROM INVOICE
          WHERE PaymentStatus='Paid'
            AND MONTH(InvoiceDate)=MONTH(CURDATE()) AND YEAR(InvoiceDate)=YEAR(CURDATE())) AS RevenueThisMonth,
        (SELECT COUNT(*) FROM INVOICE
          WHERE PaymentStatus='Paid'
            AND MONTH(InvoiceDate)=MONTH(CURDATE()) AND YEAR(InvoiceDate)=YEAR(CURDATE())) AS InvoicesThisMonth,
        (SELECT COALESCE(SUM(FinalAmount),0) FROM INVOICE
          WHERE PaymentStatus='Paid' AND YEAR(InvoiceDate)=YEAR(CURDATE())) AS RevenueThisYear,
        (SELECT COUNT(*) FROM INVOICE
          WHERE PaymentStatus='Paid' AND YEAR(InvoiceDate)=YEAR(CURDATE())) AS InvoicesThisYear,
        (SELECT COUNT(*) FROM ORDER_TICKET WHERE Status='Open') AS OpenOrders,
        (SELECT COALESCE(SUM(TotalAmount),0) FROM ORDER_TICKET WHERE Status='Open') AS OpenOrderValue,
        (SELECT COUNT(*) FROM DINING_TABLE WHERE Status='Occupied') AS OccupiedTables,
        (SELECT COUNT(*) FROM DINING_TABLE WHERE Status='Available') AS AvailableTables,
        (SELECT COUNT(*) FROM EMPLOYEE WHERE Status='Active') AS ActiveEmployees,
        (SELECT COUNT(*) FROM EMPLOYEE WHERE Status='OnLeave') AS OnLeaveEmployees,
        (SELECT COUNT(*) FROM v_low_stock_alert) AS LowStockCount,
        (SELECT COUNT(*) FROM CUSTOMER WHERE Status='Active') AS ActiveCustomers`
  );
  return rows[0];
}

// Doanh thu 7 ngày gần nhất (điền đủ ngày không có hoá đơn)
async function getRevenueLast7Days() {
  const [rows] = await db.query(
    `SELECT DATE(InvoiceDate) AS Day,
            COALESCE(SUM(FinalAmount), 0) AS Revenue,
            COUNT(*) AS InvoiceCount
       FROM INVOICE
      WHERE PaymentStatus='Paid'
        AND InvoiceDate >= (CURDATE() - INTERVAL 6 DAY)
      GROUP BY DATE(InvoiceDate)
      ORDER BY Day`
  );

  const map = new Map(rows.map(r => [new Date(r.Day).toISOString().slice(0, 10), r]));
  const series = [];
  for (let i = 6; i >= 0; i--) {
    const d = new Date();
    d.setHours(0, 0, 0, 0);
    d.setDate(d.getDate() - i);
    const key = d.toISOString().slice(0, 10);
    const hit = map.get(key);
    series.push({
      Day: key,
      Label: `${d.getDate()}/${d.getMonth() + 1}`,
      Revenue: hit ? Number(hit.Revenue) : 0,
      InvoiceCount: hit ? Number(hit.InvoiceCount) : 0,
    });
  }

  const max = Math.max(...series.map(s => s.Revenue), 1);
  return series.map(s => ({ ...s, Percent: Math.round((s.Revenue / max) * 100) }));
}

// Số nhân sự theo từng vai trò
async function getStaffBreakdown() {
  const [rows] = await db.query(
    `SELECT 'Manager' AS Role, COUNT(*) AS Total FROM MANAGER
     UNION ALL
     SELECT 'Cashier', COUNT(*) FROM CASHIER
     UNION ALL
     SELECT 'Waiter', COUNT(*) FROM WAITER
     UNION ALL
     SELECT 'Kitchen', COUNT(*) FROM KITCHEN`
  );
  return rows;
}

// Hóa đơn gần nhất (hoạt động gần đây của quán)
async function getRecentInvoices(limit = 6) {
  const [rows] = await db.query(
    `SELECT i.InvoiceNumber, i.InvoiceDate, i.FinalAmount, i.PaymentMethod,
            COALESCE(c.CustomerName, 'Khách lẻ') AS CustomerName,
            COALESCE(t.TableNumber, 'Mang đi') AS TableNumber,
            e.FullName AS CashierName
       FROM INVOICE i
       JOIN ORDER_TICKET o   ON o.OrderID = i.OrderID
       LEFT JOIN CUSTOMER c  ON c.CustomerID = o.CustomerID
       LEFT JOIN DINING_TABLE t ON t.TableID = o.TableID
       JOIN CASHIER cs       ON cs.EmployeeID = i.CashierID
       JOIN EMPLOYEE e       ON e.EmployeeID = cs.EmployeeID
      WHERE i.PaymentStatus='Paid'
      ORDER BY i.InvoiceDate DESC
      LIMIT ?`,
    [limit]
  );
  return rows;
}

module.exports = {
  getActiveOrders,
  getStockSnapshot,
  getCashierToday,
  getUnpaidInvoices,
  getManagerOverview,
  getRevenueLast7Days,
  getStaffBreakdown,
  getRecentInvoices,
};
