// ============================================================
// models/report.model.js
// Model cho các báo cáo - gọi SP/Function (Phần 3.3: 0.5đ)
// ============================================================
const db = require('../config/db.config');

// Gọi sp_calculate_monthly_revenue
// Lưu ý: biến người dùng (@total, @count, @avg) chỉ tồn tại trong MỘT kết nối,
// nên phải mượn cùng một connection từ pool cho cả CALL và SELECT @vars.
// (Không bật multipleStatements để tránh nới rộng rủi ro SQL injection.)
async function getMonthlyRevenue(month, year) {
  const conn = await db.getConnection();
  try {
    await conn.query(
      'CALL sp_calculate_monthly_revenue(?, ?, @total, @count, @avg)',
      [month, year]
    );
    const [rows] = await conn.query(
      'SELECT @total AS Total, @count AS InvoiceCount, @avg AS AvgInvoice'
    );
    const varsRow = rows[0];
    return {
      month,
      year,
      total: varsRow.Total,
      invoiceCount: varsRow.InvoiceCount,
      avgInvoice: varsRow.AvgInvoice,
    };
  } finally {
    conn.release();
  }
}

// Gọi sp_get_top_selling_items
async function getTopSellingItems(limit = 10) {
  const [rows] = await db.query('CALL sp_get_top_selling_items(?)', [limit]);
  return rows[0];
}

// Gọi sp_get_low_stock_ingredients
async function getLowStockAlert() {
  const [rows] = await db.query('CALL sp_get_low_stock_ingredients()');
  return rows[0];
}

// Gọi fn_calculate_order_total (dùng trong SELECT)
async function calculateOrderTotal(orderId) {
  const [rows] = await db.query(
    'SELECT fn_calculate_order_total(?) AS Total',
    [orderId]
  );
  return rows[0].Total;
}

// Doanh thu theo phương thức thanh toán
async function getRevenueByPaymentMethod(month, year) {
  const [rows] = await db.query(
    `SELECT PaymentMethod,
            COUNT(*) AS InvoiceCount,
            SUM(FinalAmount) AS TotalRevenue,
            AVG(FinalAmount) AS AvgValue
     FROM INVOICE
     WHERE PaymentStatus='Paid'
       ${month ? 'AND MONTH(InvoiceDate) = ?' : ''}
       ${year ? 'AND YEAR(InvoiceDate) = ?' : ''}
     GROUP BY PaymentMethod
     ORDER BY TotalRevenue DESC`,
    [month, year].filter(v => v !== undefined && v !== null)
  );
  return rows;
}

// Doanh thu theo khu vực
async function getRevenueByZone(month, year) {
  const [rows] = await db.query(
    `SELECT z.ZoneName,
            COUNT(DISTINCT o.OrderID) AS OrderCount,
            SUM(o.TotalAmount) AS TotalRevenue
     FROM ZONE z
     JOIN DINING_TABLE t ON t.ZoneID = z.ZoneID
     JOIN ORDER_TICKET o ON o.TableID = t.TableID
     WHERE o.Status='Paid'
       ${month ? 'AND MONTH(o.OrderDate) = ?' : ''}
       ${year ? 'AND YEAR(o.OrderDate) = ?' : ''}
     GROUP BY z.ZoneName
     HAVING SUM(o.TotalAmount) > 0
     ORDER BY TotalRevenue DESC`,
    [month, year].filter(v => v !== undefined && v !== null)
  );
  return rows;
}

// Tổng quan dashboard
async function getDashboardStats() {
  const [rows] = await db.query(
    `SELECT
       (SELECT COUNT(*) FROM EMPLOYEE WHERE Status='Active') AS ActiveEmployees,
       (SELECT COUNT(*) FROM MENU_ITEM WHERE Status='Available') AS AvailableMenuItems,
       (SELECT COUNT(*) FROM DINING_TABLE WHERE Status='Available') AS AvailableTables,
       (SELECT COUNT(*) FROM CUSTOMER WHERE Status='Active') AS ActiveCustomers,
       (SELECT COUNT(*) FROM ORDER_TICKET WHERE Status='Open') AS OpenOrders,
       (SELECT COUNT(*) FROM ORDER_TICKET WHERE Status='Paid' AND DATE(OrderDate)=CURRENT_DATE) AS PaidOrdersToday,
       (SELECT COALESCE(SUM(FinalAmount),0) FROM INVOICE WHERE PaymentStatus='Paid' AND DATE(InvoiceDate)=CURRENT_DATE) AS RevenueToday,
       (SELECT COALESCE(SUM(FinalAmount),0) FROM INVOICE WHERE PaymentStatus='Paid' AND MONTH(InvoiceDate)=MONTH(CURRENT_DATE) AND YEAR(InvoiceDate)=YEAR(CURRENT_DATE)) AS RevenueThisMonth,
       (SELECT COUNT(*) FROM v_low_stock_alert) AS LowStockCount
    `
  );
  return rows[0];
}

// ============================================================
// Doanh thu theo NGÀY / THÁNG / NĂM (Manager)
// Tháng vẫn dùng stored procedure sp_calculate_monthly_revenue;
// ngày và năm dùng truy vấn tổng hợp trực tiếp trên INVOICE.
// ============================================================
const PERIODS = ['day', 'month', 'year'];

function normalizePeriod({ period = 'month', date, month, year } = {}) {
  const now = new Date();
  const safePeriod = PERIODS.includes(period) ? period : 'month';
  return {
    period: safePeriod,
    date: date || now.toISOString().slice(0, 10),
    month: Number(month) || now.getMonth() + 1,
    year: Number(year) || now.getFullYear(),
  };
}

// Điều kiện WHERE trên INVOICE theo kỳ
function invoicePeriodFilter({ period, date, month, year }) {
  if (period === 'day') return { sql: 'DATE(InvoiceDate) = ?', params: [date] };
  if (period === 'year') return { sql: 'YEAR(InvoiceDate) = ?', params: [year] };
  return { sql: 'MONTH(InvoiceDate) = ? AND YEAR(InvoiceDate) = ?', params: [month, year] };
}

// Điều kiện WHERE trên ORDER_TICKET theo kỳ
function orderPeriodFilter({ period, date, month, year }) {
  if (period === 'day') return { sql: 'DATE(o.OrderDate) = ?', params: [date] };
  if (period === 'year') return { sql: 'YEAR(o.OrderDate) = ?', params: [year] };
  return { sql: 'MONTH(o.OrderDate) = ? AND YEAR(o.OrderDate) = ?', params: [month, year] };
}

function periodLabel(opts) {
  const { period, date, month, year } = normalizePeriod(opts);
  if (period === 'day') {
    const [y, m, d] = date.split('-');
    return `ngày ${d}/${m}/${y}`;
  }
  if (period === 'year') return `năm ${year}`;
  return `tháng ${month}/${year}`;
}

async function getRevenueSummary(opts) {
  const normalized = normalizePeriod(opts);

  if (normalized.period === 'month') {
    const sp = await getMonthlyRevenue(normalized.month, normalized.year);
    return {
      ...sp,
      period: normalized.period,
      label: periodLabel(normalized),
      ...normalized,
    };
  }

  const filter = invoicePeriodFilter(normalized);
  const [rows] = await db.query(
    `SELECT COALESCE(SUM(FinalAmount),0) AS Total,
            COUNT(*) AS InvoiceCount,
            COALESCE(AVG(FinalAmount),0) AS AvgInvoice
       FROM INVOICE
      WHERE PaymentStatus='Paid' AND ${filter.sql}`,
    filter.params
  );

  return {
    total: rows[0].Total,
    invoiceCount: rows[0].InvoiceCount,
    avgInvoice: rows[0].AvgInvoice,
    period: normalized.period,
    label: periodLabel(normalized),
    ...normalized,
  };
}

async function getRevenueBreakdown(opts) {
  const normalized = normalizePeriod(opts);
  const invFilter = invoicePeriodFilter(normalized);
  const ordFilter = orderPeriodFilter(normalized);

  const [byMethod] = await db.query(
    `SELECT PaymentMethod,
            COUNT(*) AS InvoiceCount,
            SUM(FinalAmount) AS TotalRevenue,
            AVG(FinalAmount) AS AvgValue
       FROM INVOICE
      WHERE PaymentStatus='Paid' AND ${invFilter.sql}
      GROUP BY PaymentMethod
      ORDER BY TotalRevenue DESC`,
    invFilter.params
  );

  const [byZone] = await db.query(
    `SELECT z.ZoneName,
            COUNT(DISTINCT o.OrderID) AS OrderCount,
            SUM(o.TotalAmount) AS TotalRevenue
       FROM ORDER_TICKET o
       JOIN DINING_TABLE t ON t.TableID = o.TableID
       JOIN ZONE z ON z.ZoneID = t.ZoneID
      WHERE o.Status='Paid' AND ${ordFilter.sql}
      GROUP BY z.ZoneName
      HAVING SUM(o.TotalAmount) > 0
      ORDER BY TotalRevenue DESC`,
    ordFilter.params
  );

  return { byMethod, byZone };
}

// Chuỗi doanh thu: theo giờ (ngày) / theo ngày (tháng) / theo tháng (năm)
async function getRevenueSeries(opts) {
  const normalized = normalizePeriod(opts);
  const { period, date, month, year } = normalized;
  let rows = [];
  let labels = [];

  if (period === 'day') {
    const [data] = await db.query(
      `SELECT HOUR(InvoiceDate) AS Bucket,
              COALESCE(SUM(FinalAmount),0) AS Revenue,
              COUNT(*) AS InvoiceCount
         FROM INVOICE
        WHERE PaymentStatus='Paid' AND DATE(InvoiceDate) = ?
        GROUP BY HOUR(InvoiceDate)
        ORDER BY Bucket`,
      [date]
    );
    rows = data;
    labels = Array.from({ length: 24 }, (_, h) => ({ Bucket: h, Label: `${h}h` }));
  } else if (period === 'year') {
    const [data] = await db.query(
      `SELECT MONTH(InvoiceDate) AS Bucket,
              COALESCE(SUM(FinalAmount),0) AS Revenue,
              COUNT(*) AS InvoiceCount
         FROM INVOICE
        WHERE PaymentStatus='Paid' AND YEAR(InvoiceDate) = ?
        GROUP BY MONTH(InvoiceDate)
        ORDER BY Bucket`,
      [year]
    );
    rows = data;
    labels = Array.from({ length: 12 }, (_, i) => ({ Bucket: i + 1, Label: `T${i + 1}` }));
  } else {
    const [data] = await db.query(
      `SELECT DAY(InvoiceDate) AS Bucket,
              COALESCE(SUM(FinalAmount),0) AS Revenue,
              COUNT(*) AS InvoiceCount
         FROM INVOICE
        WHERE PaymentStatus='Paid' AND MONTH(InvoiceDate) = ? AND YEAR(InvoiceDate) = ?
        GROUP BY DAY(InvoiceDate)
        ORDER BY Bucket`,
      [month, year]
    );
    rows = data;
    const daysInMonth = new Date(year, month, 0).getDate();
    labels = Array.from({ length: daysInMonth }, (_, i) => ({ Bucket: i + 1, Label: String(i + 1) }));
  }

  const map = new Map(rows.map(r => [Number(r.Bucket), r]));
  const series = labels.map(({ Bucket, Label }) => {
    const hit = map.get(Bucket);
    return {
      Bucket,
      Label,
      Revenue: hit ? Number(hit.Revenue) : 0,
      InvoiceCount: hit ? Number(hit.InvoiceCount) : 0,
    };
  });

  const max = Math.max(...series.map(s => s.Revenue), 1);
  return series.map(s => ({ ...s, Percent: Math.round((s.Revenue / max) * 100) }));
}

// ============================================================
// Thống kê thanh toán theo 2 phương thức mà thu ngân sử dụng:
// tiền mặt (Cash) và chuyển khoản (Transfer).
//   cash     - hoá đơn đã thu tiền mặt
//   transfer - hoá đơn chuyển khoản đã nhận tiền
//   unpaid   - hoá đơn chuyển khoản còn chờ khách chuyển
// ============================================================
async function getPaymentReport(opts) {
  const normalized = normalizePeriod(opts);
  const filter = invoicePeriodFilter(normalized);

  const [rows] = await db.query(
    `SELECT i.InvoiceID, i.InvoiceNumber, i.InvoiceDate, i.SubTotal, i.DiscountAmount,
            i.TaxAmount, i.FinalAmount, i.PaymentMethod, i.PaymentStatus,
            i.OrderID,
            COALESCE(t.TableNumber, 'Mang đi') AS TableNumber,
            COALESCE(z.ZoneName, '—') AS ZoneName,
            COALESCE(c.CustomerName, 'Khách lẻ') AS CustomerName,
            e.FullName AS CashierName
       FROM INVOICE i
       JOIN ORDER_TICKET o      ON o.OrderID = i.OrderID
       LEFT JOIN DINING_TABLE t ON t.TableID = o.TableID
       LEFT JOIN ZONE z         ON z.ZoneID = t.ZoneID
       LEFT JOIN CUSTOMER c     ON c.CustomerID = o.CustomerID
       JOIN EMPLOYEE e          ON e.EmployeeID = i.CashierID
      WHERE ${filter.sql.replace('InvoiceDate', 'i.InvoiceDate')}
      ORDER BY i.InvoiceDate DESC`,
    filter.params
  );

  const pick = (method, status) => rows.filter(
    r => r.PaymentMethod === method && r.PaymentStatus === status
  );
  const sum = list => list.reduce((s, r) => s + Number(r.FinalAmount), 0);

  const cash = pick('Cash', 'Paid');
  const transfer = pick('Transfer', 'Paid');
  const unpaid = pick('Transfer', 'Unpaid');

  return {
    ...normalized,
    label: periodLabel(normalized),
    cash,
    transfer,
    unpaid,
    summary: {
      cashCount: cash.length,
      cashTotal: sum(cash),
      transferCount: transfer.length,
      transferTotal: sum(transfer),
      unpaidCount: unpaid.length,
      unpaidTotal: sum(unpaid),
      collectedCount: cash.length + transfer.length,
      collectedTotal: sum(cash) + sum(transfer),
    },
  };
}

module.exports = {
  getMonthlyRevenue,
  getTopSellingItems,
  getLowStockAlert,
  calculateOrderTotal,
  getRevenueByPaymentMethod,
  getRevenueByZone,
  getDashboardStats,
  getRevenueSummary,
  getRevenueBreakdown,
  getRevenueSeries,
  getPaymentReport,
  normalizePeriod,
  PERIODS,
};
