// ============================================================
// controllers/report.controller.js
// Gọi SP/Function từ ứng dụng - Phần 3.3 (0.5đ gọi SP)
// Doanh thu hỗ trợ 3 kỳ: theo ngày / theo tháng / theo năm
// ============================================================
const reportModel = require('../models/report.model');

// GET /reports - trang chính báo cáo: hiển thị số liệu thật của tháng hiện tại
async function index(req, res) {
  try {
    // Trang tổng hợp: nhìn theo cả năm để thấy bức tranh doanh thu;
    // các trang chi tiết vẫn cho chọn ngày / tháng / năm.
    const opts = { period: 'year' };
    const [revenue, topItems, payments, lowStock] = await Promise.all([
      reportModel.getRevenueSummary(opts),
      reportModel.getTopSellingItems(5),
      reportModel.getPaymentReport({ period: 'year' }),
      reportModel.getLowStockAlert(),
    ]);

    const topMax = topItems.reduce((m, i) => Math.max(m, Number(i.TotalQuantity) || 0), 0) || 1;

    res.render('reports/index', {
      title: 'Báo cáo',
      user: req.session.user,
      revenue,
      topItems,
      topMax,
      payments,
      lowStock,
    });
  } catch (err) {
    console.error('Report hub error:', err);
    res.status(500).render('errors/500', {
      title: 'Lỗi báo cáo', user: req.session.user, error: { message: err.message },
    });
  }
}

// GET /reports/revenue?period=day|month|year
async function revenue(req, res) {
  try {
    const opts = {
      period: req.query.period || 'month',
      date: req.query.date || undefined,
      month: req.query.month,
      year: req.query.year,
    };

    const result = await reportModel.getRevenueSummary(opts);
    const { byMethod, byZone } = await reportModel.getRevenueBreakdown(opts);
    const series = await reportModel.getRevenueSeries(opts);

    res.render('reports/revenue', {
      title: `Doanh thu ${result.label}`,
      user: req.session.user,
      period: result.period,
      date: result.date,
      month: result.month,
      year: result.year,
      label: result.label,
      result,
      byMethod,
      byZone,
      series,
      seriesMax: Math.max(...series.map(s => s.Revenue), 0),
    });
  } catch (err) {
    console.error('Revenue report error:', err);
    res.status(500).render('errors/500', {
      title: 'Lỗi', user: req.session.user,
      error: { message: err.message },
    });
  }
}

// GET /reports/payments?period=day|month|year
// Tách riêng đơn thu tiền mặt và đơn chuyển khoản để quản lý đối soát
async function payments(req, res) {
  try {
    const opts = {
      period: req.query.period || 'day',
      date: req.query.date || undefined,
      month: req.query.month,
      year: req.query.year,
    };

    const report = await reportModel.getPaymentReport(opts);

    res.render('reports/payments', {
      title: `Thanh toán ${report.label}`,
      user: req.session.user,
      report,
    });
  } catch (err) {
    console.error('Payment report error:', err);
    res.status(500).render('errors/500', {
      title: 'Lỗi', user: req.session.user, error: { message: err.message },
    });
  }
}

// GET /reports/top-items - top món bán chạy
async function topItems(req, res) {
  try {
    const limit = parseInt(req.query.limit) || 10;
    const items = await reportModel.getTopSellingItems(limit);
    res.render('reports/top_items', {
      title: 'Top món bán chạy',
      user: req.session.user,
      items, limit,
    });
  } catch (err) {
    console.error('Top items error:', err);
    res.status(500).render('errors/500', {
      title: 'Lỗi', user: req.session.user,
      error: { message: err.message },
    });
  }
}

// GET /reports/low-stock - cảnh báo nguyên liệu sắp hết
async function lowStock(req, res) {
  try {
    const items = await reportModel.getLowStockAlert();
    res.render('reports/low_stock', {
      title: 'Cảnh báo tồn kho',
      user: req.session.user,
      items,
    });
  } catch (err) {
    console.error('Low stock error:', err);
    res.status(500).render('errors/500', {
      title: 'Lỗi', user: req.session.user,
      error: { message: err.message },
    });
  }
}

module.exports = { index, revenue, payments, topItems, lowStock };
