// ============================================================
// app.js - Entry point (Vai trò: bootstrap ứng dụng)
// Bistro 03 - Restaurant & Café Management System
// BTL2 - Hệ Cơ Sở Dữ Liệu (CO2013) - HK261
// Nhóm 03: Tuấn (2353272) – Trưởng nhóm, Hiếu (2352325)
// ============================================================
require('dotenv').config();

const express = require('express');
const session = require('express-session');
const bodyParser = require('body-parser');
const methodOverride = require('method-override');
const path = require('path');

const app = express();
const PORT = process.env.PORT || 3000;

// ============================================================
// View engine: EJS
// ============================================================
app.set('view engine', 'ejs');
app.set('views', path.join(__dirname, 'views'));

// ============================================================
// Middleware
// ============================================================
app.use(bodyParser.urlencoded({ extended: true }));
app.use(bodyParser.json());
app.use(methodOverride('_method'));  // Cho phép PUT/DELETE qua form HTML
app.use(express.static(path.join(__dirname, 'public')));

// Session config
app.use(session({
  secret: process.env.SESSION_SECRET || 'bistro03-secret-key-2026',
  resave: false,
  saveUninitialized: false,
  cookie: {
    secure: false,  // true nếu HTTPS
    httpOnly: true,
    maxAge: 8 * 60 * 60 * 1000,  // 8 giờ
  },
}));

// Flash messages helper + global view helpers
app.use((req, res, next) => {
  res.locals.flash = req.session.flash || {};
  delete req.session.flash;
  req.flash = (type, msg) => {
    if (!req.session.flash) req.session.flash = {};
    req.session.flash[type] = msg;
  };
  res.locals.currentUser = req.session.user || null;
  res.locals.currentPath = req.path;  // dùng cho trạng thái active của sidebar
  // Global helpers usable in all EJS views
  res.locals.formatVND = (n) => {
    if (n === null || n === undefined || isNaN(Number(n))) return '0 ₫';
    return Number(n).toLocaleString('vi-VN') + ' ₫';
  };
  res.locals.formatDate = (d) => {
    if (!d) return '—';
    const dt = new Date(d);
    return dt.toLocaleString('vi-VN', { dateStyle: 'short', timeStyle: 'short' });
  };
  res.locals.formatDateOnly = (d) => {
    if (!d) return '—';
    const dt = new Date(d);
    return dt.toLocaleDateString('vi-VN');
  };
  // Thời gian đã trôi qua kể từ lúc khách order (phút -> chuỗi dễ đọc)
  res.locals.formatElapsed = (minutes) => {
    const m = Number(minutes);
    if (!isFinite(m) || m < 0) return '—';
    if (m < 60) return `${Math.round(m)} phút`;
    const h = Math.floor(m / 60);
    const rest = Math.round(m % 60);
    if (h < 24) return rest > 0 ? `${h} giờ ${rest} phút` : `${h} giờ`;
    return `${Math.floor(h / 24)} ngày ${h % 24} giờ`;
  };
  // Nhãn trạm chế biến của món (MENU_ITEM.Station)
  res.locals.stationLabel = (station) => (station === 'Bar' ? 'Quầy pha chế' : 'Bếp');
  res.locals.stationPill = (station) => (station === 'Bar' ? 'pill--info' : 'pill--warning');

  // Nhãn + màu cho trạng thái món trong bếp (ORDER_LINE.KitchenStatus)
  res.locals.kitchenStatusMeta = {
    Pending: { label: 'Chưa xác nhận', pill: 'pill--warning', icon: 'fa-hourglass-start' },
    Cooking: { label: 'Đang nấu', pill: 'pill--info', icon: 'fa-fire-burner' },
    Ready: { label: 'Đã xong', pill: 'pill--brand', icon: 'fa-bell-concierge' },
    Served: { label: 'Đã bê ra', pill: 'pill--success', icon: 'fa-circle-check' },
  };
  res.locals.kitchenNextStatus = { Pending: 'Cooking', Cooking: 'Ready', Ready: 'Served', Served: null };
  res.locals.kitchenNextLabel = {
    Pending: 'Nhận nấu',
    Cooking: 'Báo xong',
    Ready: 'Đã bê ra',
  };
  // Hành động kế tiếp trên 1 dòng món, theo vai trò đang đăng nhập:
  //   Kitchen: Pending -> Cooking -> Ready
  //   Waiter : Ready -> Served
  //   Manager: mọi bước
  res.locals.lineActionFor = (role, status) => {
    if (status === 'Pending' && (role === 'Kitchen' || role === 'Manager')) {
      return { next: 'Cooking', label: 'Nhận nấu', icon: 'fa-fire-burner' };
    }
    if (status === 'Cooking' && (role === 'Kitchen' || role === 'Manager')) {
      return { next: 'Ready', label: 'Báo xong', icon: 'fa-bell' };
    }
    if (status === 'Ready' && (role === 'Waiter' || role === 'Manager')) {
      return { next: 'Served', label: 'Đã phục vụ', icon: 'fa-circle-check' };
    }
    return null;
  };
  res.locals.paymentLabel = (m) =>
    ({ Cash: 'Tiền mặt', Transfer: 'Chuyển khoản', Card: 'Thẻ', QR: 'QR' }[m] || m || '—');
  res.locals.paymentPill = (m) => (m === 'Cash' ? 'pill--success' : m === 'Transfer' ? 'pill--info' : '');
  res.locals.orderTypeLabel = (type) => (type === 'Takeaway' ? 'Mang đi' : 'Tại quán');
  res.locals.roleLabel = (role) => ({
    Owner: 'Chủ doanh nghiệp',
    Manager: 'Quản lý',
    Cashier: 'Thu ngân',
    Waiter: 'Phục vụ',
    Kitchen: 'Bếp',
    Admin: 'Quản trị',
  }[role] || role || '—');
  res.locals.buildPaginationQuery = (query, overrides) => {
    const merged = { ...query, ...overrides };
    return Object.keys(merged)
      .filter(k => merged[k] !== undefined && merged[k] !== null && merged[k] !== '')
      .map(k => encodeURIComponent(k) + '=' + encodeURIComponent(merged[k]))
      .join('&');
  };
  next();
});

// ============================================================
// Routes
// ============================================================
const routes = require('./routes');
app.use(routes);

// ============================================================
// Error handlers
// ============================================================
const { notFound, errorHandler } = require('./middlewares/error.middleware');
app.use(notFound);
app.use(errorHandler);

// ============================================================
// Start server
// ============================================================
app.listen(PORT, () => {
  console.log('==============================================');
  console.log(`  🍽️  Bistro 03 Management System`);
  console.log(`  📡 Server: http://localhost:${PORT}`);
  console.log(`  👤 Login: http://localhost:${PORT}/auth/login`);
  console.log(`  📅 Date : ${new Date().toLocaleString('vi-VN')}`);
  console.log('==============================================');
});

module.exports = app;
