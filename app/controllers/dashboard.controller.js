// ============================================================
// controllers/dashboard.controller.js
// Mỗi vai trò có một bảng điều khiển riêng, dữ liệu riêng:
//   Manager -> doanh thu ngày/tháng/năm, nhân sự, tồn kho
//   Cashier -> đơn chờ thanh toán, hoá đơn chờ chuyển khoản, doanh thu ca
//   Waiter  -> bàn/khu vực, món đã xong cần bê ra, thời gian chờ
//   Kitchen -> đơn mới chưa xác nhận, món đang nấu, xác nhận món xong
// ============================================================
const dashboardModel = require('../models/dashboard.model');
const orderModel = require('../models/order.model');

async function show(req, res) {
  const user = req.session.user;

  try {
    if (user.role === 'Manager' || user.role === 'Admin' || user.role === 'Owner') {
      return await showManager(req, res, user);
    }
    if (user.role === 'Cashier') {
      return await showCashier(req, res, user);
    }
    if (user.role === 'Kitchen') {
      return await showKitchen(req, res, user);
    }
    return await showWaiter(req, res, user);
  } catch (err) {
    console.error('Dashboard error:', err);
    return res.status(500).render('errors/500', {
      title: 'Lỗi bảng điều khiển',
      user,
      error: { message: err.message },
    });
  }
}

async function showManager(req, res, user) {
  const [overview, last7Days, staffBreakdown, recentInvoices, stock] = await Promise.all([
    dashboardModel.getManagerOverview(),
    dashboardModel.getRevenueLast7Days(),
    dashboardModel.getStaffBreakdown(),
    dashboardModel.getRecentInvoices(6),
    dashboardModel.getStockSnapshot(),
  ]);

  const lowStock = stock.filter(s => s.StockStatus !== 'OK').slice(0, 6);

  return res.render('dashboard/manager', {
    title: 'Bảng điều khiển quản lý',
    user,
    overview,
    last7Days,
    staffBreakdown,
    recentInvoices,
    lowStock,
    stockTotals: {
      total: stock.length,
      critical: stock.filter(s => s.StockStatus === 'CRITICAL').length,
      warning: stock.filter(s => s.StockStatus === 'WARNING').length,
    },
  });
}

async function showCashier(req, res, user) {
  const [orders, stock, myToday, unpaidInvoices] = await Promise.all([
    dashboardModel.getActiveOrders(),
    dashboardModel.getStockSnapshot(),
    dashboardModel.getCashierToday(user.employeeId),
    dashboardModel.getUnpaidInvoices(),
  ]);

  // Đơn đã có hoá đơn (kể cả đang chờ chuyển khoản) không hiện lại ở mục thu tiền
  const awaitingPayment = orders.filter(o => o.AllServed && !o.InvoiceStatus);
  const lowStock = stock.filter(s => s.StockStatus !== 'OK');

  return res.render('dashboard/cashier', {
    title: 'Bảng điều khiển thu ngân',
    user,
    orders,
    awaitingPayment,
    lowStock,
    stockTotals: {
      total: stock.length,
      critical: stock.filter(s => s.StockStatus === 'CRITICAL').length,
      warning: stock.filter(s => s.StockStatus === 'WARNING').length,
    },
    myToday,
    unpaidInvoices,
    paymentMethods: orderModel.PAYMENT_METHODS,
    paymentLabels: orderModel.PAYMENT_LABELS,
  });
}

async function showKitchen(req, res, user) {
  const orders = await dashboardModel.getActiveOrders();

  // Trạm của nhân viên: "Quầy bar" -> Bar, còn lại -> bếp.
  // Bếp chỉ thấy món ăn, pha chế chỉ thấy đồ uống.
  const station = await orderModel.getStaffStation(user.employeeId);

  // Bếp chỉ quan tâm món chưa bê ra: Chưa xác nhận / Đang nấu / Đã xong
  const tickets = orders
    .map(o => {
      const lines = o.Lines.filter(
        l => l.KitchenStatus !== 'Served' && (!station || l.Station === station)
      );
      return {
        ...o,
        Lines: lines,
        PendingLines: lines.filter(l => l.KitchenStatus === 'Pending').length,
        CookingLines: lines.filter(l => l.KitchenStatus === 'Cooking').length,
        ReadyLines: lines.filter(l => l.KitchenStatus === 'Ready').length,
      };
    })
    .filter(o => o.Lines.length > 0)
    .sort((a, b) => {
      // Đơn có món chờ lâu nhất lên trước
      const aPending = a.PendingLines > 0 ? 1 : 0;
      const bPending = b.PendingLines > 0 ? 1 : 0;
      if (aPending !== bPending) return bPending - aPending;
      return b.ElapsedMinutes - a.ElapsedMinutes;
    });

  const queue = {
    tickets: tickets.length,
    pending: tickets.reduce((s, o) => s + o.PendingLines, 0),
    cooking: tickets.reduce((s, o) => s + o.CookingLines, 0),
    ready: tickets.reduce((s, o) => s + o.ReadyLines, 0),
    takeaway: new Set(tickets.filter(o => o.OrderType === 'Takeaway').map(o => o.OrderID)).size,
    waitingLongest: tickets.length > 0 ? Math.max(...tickets.map(o => o.ElapsedMinutes)) : 0,
  };

  return res.render('dashboard/kitchen', {
    title: station === 'Bar' ? 'Bảng điều khiển pha chế' : 'Bảng điều khiển bếp',
    user,
    tickets,
    queue,
    station: station || 'Kitchen',
    stationLabel: station === 'Bar' ? 'Quầy pha chế' : 'Bếp',
  });
}

async function showWaiter(req, res, user) {
  const mineOnly = req.query.mine === '1';
  const orders = await dashboardModel.getActiveOrders({
    waiterId: mineOnly ? user.employeeId : null,
  });

  const queue = {
    orders: orders.length,
    tables: new Set(orders.filter(o => o.OrderType === 'Dine-in').map(o => o.TableNumber)).size,
    takeaway: orders.filter(o => o.OrderType === 'Takeaway').length,
    pending: orders.reduce((s, o) => s + o.PendingLines, 0),
    cooking: orders.reduce((s, o) => s + o.CookingLines, 0),
    ready: orders.reduce((s, o) => s + o.ReadyLines, 0),
    served: orders.reduce((s, o) => s + o.ServedLines, 0),
    missing: orders.reduce((s, o) => s + o.MissingLines, 0),
    waitingLongest: orders.length > 0 ? Math.max(...orders.map(o => o.ElapsedMinutes)) : 0,
  };

  // Số món đang chờ phục vụ theo từng bàn (bàn còn món chưa bê ra)
  const tableMap = new Map();
  for (const o of orders) {
    if (!o.TableID) continue;
    if (!tableMap.has(o.TableID)) {
      tableMap.set(o.TableID, {
        TableID: o.TableID,
        TableNumber: o.TableNumber,
        ZoneName: o.ZoneName,
        OrderID: o.OrderID,
        WaitingLines: 0,
        ReadyLines: 0,
      });
    }
    const entry = tableMap.get(o.TableID);
    entry.WaitingLines += o.MissingLines;
    entry.ReadyLines += o.ReadyLines;
  }
  const tableQueues = [...tableMap.values()]
    .filter(t => t.WaitingLines > 0)
    .sort((a, b) => b.WaitingLines - a.WaitingLines);

  // Đơn của chính waiter đang đăng nhập lên trước
  const sorted = [...orders].sort((a, b) => {
    const aMine = a.WaiterID === user.employeeId ? 0 : 1;
    const bMine = b.WaiterID === user.employeeId ? 0 : 1;
    if (aMine !== bMine) return aMine - bMine;
    return b.ElapsedMinutes - a.ElapsedMinutes;
  });

  return res.render('dashboard/waiter', {
    title: 'Bảng điều khiển phục vụ',
    user,
    orders: sorted,
    queue,
    tableQueues,
    mineOnly,
  });
}

module.exports = { show };
