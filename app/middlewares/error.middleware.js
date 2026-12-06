// ============================================================
// middlewares/error.middleware.js
// Xử lý lỗi tập trung
// ============================================================

// 404 handler
function notFound(req, res, next) {
  res.status(404);
  res.render('errors/404', {
    title: '404 - Không tìm thấy trang',
    user: req.session && req.session.user,
    url: req.originalUrl,
  });
}

// Error handler tổng
function errorHandler(err, req, res, next) {
  console.error('🔥 Error:', err.message);
  const status = err.status || 500;
  res.status(status);
  res.render('errors/500', {
    title: `${status} - Lỗi hệ thống`,
    user: req.session && req.session.user,
    error: process.env.NODE_ENV === 'development' ? err : { message: err.message },
  });
}

module.exports = { notFound, errorHandler };
