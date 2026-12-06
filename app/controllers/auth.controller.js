// ============================================================
// controllers/auth.controller.js
// Xử lý Login/Logout - Phần 3.3 (0.5đ)
// ============================================================
const authModel = require('../models/auth.model');
const crypto = require('crypto');

// Hiển thị form login
function showLogin(req, res) {
  res.render('auth/login', {
    title: 'Đăng nhập',
    error: null,
    username: '',
    user: null,
  });
}

// Xử lý đăng nhập
async function doLogin(req, res) {
  const { username, password } = req.body;

  // Validate input - yêu cầu Phần 3.3: kiểm tra hợp lệ dữ liệu
  if (!username || !password) {
    return res.render('auth/login', {
      title: 'Đăng nhập',
      error: 'Vui lòng nhập đầy đủ tên đăng nhập và mật khẩu',
      username: username || '',
      user: null,
    });
  }
  if (username.length < 3) {
    return res.render('auth/login', {
      title: 'Đăng nhập',
      error: 'Tên đăng nhập phải từ 3 ký tự trở lên',
      username,
      user: null,
    });
  }
  if (password.length < 6) {
    return res.render('auth/login', {
      title: 'Đăng nhập',
      error: 'Mật khẩu phải từ 6 ký tự trở lên',
      username,
      user: null,
    });
  }

  try {
    const user = await authModel.getByUsername(username);

    if (!user) {
      return res.render('auth/login', {
        title: 'Đăng nhập',
        error: 'Tên đăng nhập không tồn tại hoặc đã bị vô hiệu hóa',
        username,
        user: null,
      });
    }

    // Hash password nhập vào (SHA2-256) và so sánh
    const hashedInput = crypto.createHash('sha256').update(password).digest('hex');

    // Lưu ý: PasswordHash trong DB đã được chèn bằng SHA2 của 'Bistro@2026'
    // Cách kiểm tra: so sánh chuỗi hex
    if (hashedInput.toLowerCase() !== user.PasswordHash.toLowerCase()) {
      // Nếu hash trong DB là chuỗi 64 ký tự hex, so sánh trực tiếp
      // (Trong thực tế nên dùng bcrypt, ở đây dùng SHA2 cho đơn giản)
      return res.render('auth/login', {
        title: 'Đăng nhập',
        error: 'Mật khẩu không đúng',
        username,
        user: null,
      });
    }

    // Đăng nhập thành công - tạo session
    req.session.isLoggedIn = true;
    req.session.user = {
      accountId: user.AccountID,
      employeeId: user.EmployeeID,
      username: user.Username,
      fullName: user.FullName,
      role: user.Role,
    };

    // Cập nhật LastLogin
    await authModel.updateLastLogin(user.AccountID);

    // Redirect về trang đã yêu cầu trước đó, hoặc dashboard
    const returnTo = req.session.returnTo || '/dashboard';
    delete req.session.returnTo;

    req.flash && req.flash('success', `Chào mừng ${user.FullName}!`);
    res.redirect(returnTo);
  } catch (err) {
    console.error('Login error:', err);
    res.render('auth/login', {
      title: 'Đăng nhập',
      error: 'Có lỗi hệ thống: ' + err.message,
      username,
      user: null,
    });
  }
}

// Xử lý đăng xuất
function doLogout(req, res) {
  req.session.destroy((err) => {
    if (err) {
      console.error('Logout error:', err);
    }
    res.redirect('/auth/login');
  });
}

// Dashboard đã tách riêng theo vai trò ở controllers/dashboard.controller.js
module.exports = { showLogin, doLogin, doLogout };
