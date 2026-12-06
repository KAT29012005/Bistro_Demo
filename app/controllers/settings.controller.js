// ============================================================
// controllers/settings.controller.js
// Trang "Liên hệ & cấu hình" của Manager: thông tin developer,
// hotline và địa chỉ quán. Chỉ Manager được truy cập.
// ============================================================
const settingsModel = require('../models/settings.model');
const { bankConfig } = require('../config/payment.util');

async function index(req, res) {
  try {
    const settings = await settingsModel.getAll();
    const role = req.session.user.role;
    return res.render('settings/index', {
      title: 'Liên hệ & cấu hình',
      user: req.session.user,
      settings,
      bank: bankConfig(),
      // Mọi vai trò xem được; chỉ Quản lý / Chủ doanh nghiệp được sửa
      canEdit: role === 'Manager' || role === 'Owner' || role === 'Admin',
      saved: req.query.saved === '1',
    });
  } catch (err) {
    console.error('Settings index error:', err);
    return res.status(500).render('errors/500', {
      title: 'Lỗi cấu hình',
      user: req.session.user,
      error: { message: err.message },
    });
  }
}

async function update(req, res) {
  try {
    await settingsModel.update(req.body);
    req.flash('success', 'Đã lưu thông tin liên hệ và cấu hình hệ thống.');
    return res.redirect('/settings');
  } catch (err) {
    req.flash('danger', 'Không lưu được cấu hình: ' + err.message);
    return res.redirect('/settings');
  }
}

module.exports = { index, update };
