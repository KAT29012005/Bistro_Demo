// ============================================================
// middlewares/auth.middleware.js
// Kiểm tra đăng nhập + phân quyền theo vai trò
// ============================================================
const db = require('../config/db.config');

// Làm mới tên/vai trò đang lưu trong session (tối đa 1 lần/phút).
// Nếu hồ sơ nhân sự được sửa trong CSDL (vd: sửa tên bị lỗi charset) thì
// giao diện cập nhật ngay, không bắt người dùng đăng xuất rồi đăng nhập lại.
async function refreshSessionUser(req) {
  const user = req.session && req.session.user;
  if (!user || !user.accountId) return;
  const now = Date.now();
  if (req.session.userRefreshedAt && now - req.session.userRefreshedAt < 60000) return;

  try {
    const [rows] = await db.query(
      `SELECT u.Role, e.FullName
         FROM USER_ACCOUNT u
         JOIN EMPLOYEE e ON e.EmployeeID = u.EmployeeID
        WHERE u.AccountID = ? AND u.IsActive = 1 AND e.Status = 'Active'`,
      [user.accountId]
    );
    if (rows.length > 0) {
      user.role = rows[0].Role;
      user.fullName = rows[0].FullName;
    }
    req.session.userRefreshedAt = now;
  } catch (err) {
    // Không chặn request nếu chỉ là bước làm mới thông tin hiển thị
    console.error('Refresh session user error:', err.message);
  }
}

// Middleware: yêu cầu đăng nhập để truy cập route
async function requireAuth(req, res, next) {
  if (req.session && req.session.isLoggedIn && req.session.user) {
    await refreshSessionUser(req);
    // Gia hạn session
    res.locals.currentUser = req.session.user;
    return next();
  }
  // Lưu URL gốc để redirect lại sau khi login
  req.session.returnTo = req.originalUrl;
  return res.redirect('/auth/login');
}

// Middleware: chỉ cho phép các vai trò được liệt kê.
// Phải đặt SAU requireAuth (cần req.session.user).
//
// Chủ doanh nghiệp (Owner) có toàn bộ giao diện của Quản lý, nên mọi route
// yêu cầu 'Manager' đều tự động cho Owner đi qua (một chỗ khai báo duy nhất).
function requireRole(...roles) {
  return function (req, res, next) {
    const role = req.session && req.session.user ? req.session.user.role : null;
    if (!role) {
      req.session.returnTo = req.originalUrl;
      return res.redirect('/auth/login');
    }
    if (roles.includes(role)) return next();
    if (role === 'Owner' && roles.includes('Manager')) return next();

    return res.status(403).render('errors/403', {
      title: '403 - Không có quyền truy cập',
      user: req.session.user,
      requiredRoles: roles,
      currentRole: role,
      url: req.originalUrl,
    });
  };
}

// Middleware: nếu đã đăng nhập thì không cho vào trang login nữa
function redirectIfAuth(req, res, next) {
  if (req.session && req.session.isLoggedIn) {
    return res.redirect('/dashboard');
  }
  return next();
}

// Middleware: ghi log mọi request (đơn giản)
function requestLogger(req, res, next) {
  const timestamp = new Date().toISOString();
  const user = req.session && req.session.user ? req.session.user.username : 'anonymous';
  console.log(`[${timestamp}] ${req.method} ${req.url} - user: ${user}`);
  next();
}

// Vai trò nào được xem toàn bộ giao diện quản lý (Quản lý + Chủ doanh nghiệp)
function isManagerRole(role) {
  return role === 'Manager' || role === 'Owner' || role === 'Admin';
}

module.exports = { requireAuth, requireRole, redirectIfAuth, requestLogger, isManagerRole };
