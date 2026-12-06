// ============================================================
// routes/index.js
// Định nghĩa tất cả routes + phân quyền theo vai trò
//   Manager : toàn bộ (món, công thức, đơn, nhân sự, kho, báo cáo)
//   Cashier : tạo đơn, ghi chú món, thanh toán (tiền mặt / chuyển khoản), xem kho
//   Waiter  : bảng phục vụ, bê món ra bàn
//   Kitchen : nhận đơn, xác nhận món và cập nhật tình trạng món
// ============================================================
const express = require('express');
const router = express.Router();

const authController = require('../controllers/auth.controller');
const dashboardController = require('../controllers/dashboard.controller');
const menuController = require('../controllers/menu.controller');
const orderController = require('../controllers/order.controller');
const reportController = require('../controllers/report.controller');
const staffController = require('../controllers/staff.controller');
const stockController = require('../controllers/stock.controller');
const recipeController = require('../controllers/recipe.controller');
const tableController = require('../controllers/table.controller');
const attendanceController = require('../controllers/attendance.controller');
const settingsController = require('../controllers/settings.controller');
const demoController = require('../controllers/demo.controller');
const memberController = require('../controllers/member.controller');
const { requireAuth, requireRole, redirectIfAuth } = require('../middlewares/auth.middleware');

const ALL_ROLES = ['Manager', 'Cashier', 'Waiter', 'Kitchen', 'Owner'];

// ===== Auth routes (public) =====
router.get('/auth/login', redirectIfAuth, authController.showLogin);
router.post('/auth/login', redirectIfAuth, authController.doLogin);
router.get('/auth/logout', requireAuth, authController.doLogout);

// ===== Dashboard (protected) - render theo vai trò =====
router.get('/', requireAuth, (req, res) => res.redirect('/dashboard'));
router.get('/dashboard', requireAuth, dashboardController.show);

// ===== Sơ đồ bàn theo khu vực (mọi vai trò) =====
router.get('/tables', requireAuth, tableController.index);
router.post('/tables', requireAuth, requireRole('Manager'), tableController.createTable);
// Danh sách món đang chờ của một bàn (nút "Xem món đang chờ")
router.get('/tables/:id/pending-lines', requireAuth, tableController.pendingLines);
router.post('/tables/:id/book', requireAuth, requireRole('Manager', 'Cashier'), tableController.book);
router.post('/tables/:id/release', requireAuth, requireRole('Manager', 'Cashier'), tableController.release);
// Xoá bàn: chỉ quản lý / chủ doanh nghiệp
router.post('/tables/:id/delete', requireAuth, requireRole('Manager'), tableController.removeTable);

// ===== Chấm công & lịch làm việc =====
router.get('/attendance', requireAuth, attendanceController.index);
router.post('/attendance/check-in', requireAuth, attendanceController.checkIn);
router.post('/attendance/check-out', requireAuth, attendanceController.checkOut);
router.post('/attendance/register', requireAuth, attendanceController.register);
router.post('/attendance/:id/remove', requireAuth, attendanceController.remove);
router.get('/staff/attendance', requireAuth, requireRole('Manager'), attendanceController.team);

// ===== Công cụ demo của Manager: dữ liệu mẫu / reset =====
router.post('/data/sample', requireAuth, requireRole('Manager'), demoController.loadSample);
router.post('/data/reset', requireAuth, requireRole('Manager'), demoController.resetData);

// ===== Menu CRUD routes =====
// Xem thực đơn: mọi vai trò; ghi dữ liệu: chỉ Manager
router.get('/menu', requireAuth, menuController.index);
router.get('/menu/create', requireAuth, requireRole('Manager'), menuController.showCreateForm);
router.post('/menu/create', requireAuth, requireRole('Manager'), menuController.create);
router.get('/menu/:id', requireAuth, menuController.show);
router.get('/menu/:id/edit', requireAuth, requireRole('Manager'), menuController.showEditForm);
router.post('/menu/:id/edit', requireAuth, requireRole('Manager'), menuController.update);
// method-override đổi POST + ?_method=PUT thành PUT → cần khai báo route PUT tương ứng,
// nếu không sẽ rơi vào 404 (lỗi gốc trước đây khi sửa món).
router.put('/menu/:id/edit', requireAuth, requireRole('Manager'), menuController.update);
router.delete('/menu/:id', requireAuth, requireRole('Manager'), menuController.remove);

// ===== Hội viên (thu ngân tạo/tra cứu, quản lý xem tổng hợp) =====
router.get('/members', requireAuth, requireRole('Manager', 'Cashier'), memberController.index);
// Tra cứu nhanh theo số điện thoại (dùng cho form tạo đơn) — đặt TRƯỚC /members/:id
router.get('/api/members/lookup', requireAuth, requireRole('Manager', 'Cashier'), memberController.lookup);
// Lưu hội viên mới ngay từ form tạo đơn (không cần chờ lưu đơn)
router.post('/api/members', requireAuth, requireRole('Manager', 'Cashier'), memberController.createApi);
router.get('/members/new', requireAuth, requireRole('Manager', 'Cashier'), memberController.showCreateForm);
router.post('/members', requireAuth, requireRole('Manager', 'Cashier'), memberController.create);
router.get('/members/:id', requireAuth, requireRole('Manager', 'Cashier'), memberController.show);
router.post('/members/:id/edit', requireAuth, requireRole('Manager', 'Cashier'), memberController.update);

// ===== Order routes =====
router.get('/orders', requireAuth, orderController.index);
// Nhận một đơn chưa chỉ định waiter (chỉ nhận được 1 lần)
router.post('/orders/:id/claim', requireAuth, requireRole('Waiter', 'Manager'), orderController.claim);
// Dọn dữ liệu đơn cũ theo tháng + xoá 1 đơn (quản lý / chủ doanh nghiệp)
router.post('/orders/purge', requireAuth, requireRole('Manager'), orderController.purge);
router.post('/orders/:id/delete', requireAuth, requireRole('Manager', 'Cashier'), orderController.remove);
// Tạo đơn + ghi chú món: thu ngân
router.get('/orders/create', requireAuth, requireRole('Cashier'), orderController.showCreateForm);
router.post('/orders/create', requireAuth, requireRole('Cashier'), orderController.create);
router.get('/orders/:id', requireAuth, orderController.show);
// Trạng thái món: bếp xác nhận/hoàn tất, phục vụ bê ra, quản lý toàn quyền
router.post(
  '/orders/:id/lines/:lineNo/status',
  requireAuth,
  requireRole('Kitchen', 'Waiter', 'Manager'),
  orderController.updateLineStatus
);
// Thanh toán: chỉ thu ngân (hoá đơn gắn CashierID)
router.post('/orders/:id/checkout', requireAuth, requireRole('Cashier'), orderController.checkout);
// Xác nhận khách đã chuyển khoản -> đơn mới hoàn tất
router.post('/orders/:id/confirm-payment', requireAuth, requireRole('Cashier'), orderController.confirmPayment);
// Xem/in hoá đơn (kèm QR chuyển khoản)
router.get('/orders/:id/invoice', requireAuth, requireRole('Manager', 'Cashier'), orderController.invoice);
// Huỷ đơn: chỉ quản lý (gọi sp_cancel_order)
router.post('/orders/:id/cancel', requireAuth, requireRole('Manager'), orderController.cancel);
// Cập nhật trạng thái thủ công: quản lý
router.post('/orders/:id/status', requireAuth, requireRole('Manager'), orderController.updateStatus);

// ===== Recipe routes (Manager only) =====
router.get('/recipes', requireAuth, requireRole('Manager'), recipeController.index);
router.get('/recipes/:id', requireAuth, requireRole('Manager'), recipeController.show);
router.post('/recipes/:id', requireAuth, requireRole('Manager'), recipeController.update);

// ===== Staff routes (Manager only) =====
router.get('/staff', requireAuth, requireRole('Manager'), staffController.index);
router.get('/staff/create', requireAuth, requireRole('Manager'), staffController.showCreateForm);
router.post('/staff/create', requireAuth, requireRole('Manager'), staffController.create);
router.get('/staff/:id/edit', requireAuth, requireRole('Manager'), staffController.showEditForm);
router.post('/staff/:id/edit', requireAuth, requireRole('Manager'), staffController.update);
router.post('/staff/:id/terminate', requireAuth, requireRole('Manager'), staffController.terminate);
// Xoá dữ liệu tài khoản nhân viên đã nghỉ (chỉ khi đã thu hồi)
router.post('/staff/:id/purge', requireAuth, requireRole('Manager'), staffController.purge);

// ===== Stock routes =====
// Xem kho: thu ngân + quản lý; nhập hàng: chỉ quản lý
router.get('/stock', requireAuth, requireRole('Manager', 'Cashier'), stockController.index);
router.post('/stock/restock', requireAuth, requireRole('Manager'), stockController.restock);
router.post('/stock/po/:id/receive', requireAuth, requireRole('Manager'), stockController.receive);

// ===== Report routes (Manager only) - gọi SP/Function =====
router.get('/reports', requireAuth, requireRole('Manager'), reportController.index);
router.get('/reports/revenue', requireAuth, requireRole('Manager'), reportController.revenue);
router.get('/reports/payments', requireAuth, requireRole('Manager'), reportController.payments);
router.get('/reports/top-items', requireAuth, requireRole('Manager'), reportController.topItems);
router.get('/reports/low-stock', requireAuth, requireRole('Manager'), reportController.lowStock);

// ===== Liên hệ & cấu hình =====
// Mọi vai trò xem được thông tin đội ngũ phát triển (chỉ đọc);
// chỉ Quản lý / Chủ doanh nghiệp mới được sửa.
router.get('/settings', requireAuth, settingsController.index);
router.post('/settings', requireAuth, requireRole('Manager'), settingsController.update);

module.exports = router;
