// ============================================================
// middlewares/auth.middleware.js
// Kiểm tra đăng nhập + phân quyền theo vai trò
// ============================================================

// Middleware: yêu cầu đăng nhập để truy cập route
function requireAuth(req, res, next) {
  if (req.session && req.session.isLoggedIn && req.session.user) {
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
function requireRole(...roles) {
  return function (req, res, next) {
    const role = req.session && req.session.user ? req.session.user.role : null;
    if (!role) {
      req.session.returnTo = req.originalUrl;
      return res.redirect('/auth/login');
    }
    if (roles.includes(role)) return next();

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

module.exports = { requireAuth, requireRole, redirectIfAuth, requestLogger };
