// ============================================================
// controllers/member.controller.js
// Hội viên: tra cứu theo số điện thoại, tạo tài khoản, xem hồ sơ.
//   Thu ngân : tạo + tra cứu + xem/sửa thông tin liên hệ
//   Quản lý / Chủ doanh nghiệp: thêm phần tổng hợp (số hội viên,
//   tổng chi tiêu, chi tiêu từng người)
// ============================================================
const memberModel = require('../models/member.model');

function canSeeStats(user) {
  return user && ['Manager', 'Owner', 'Admin'].includes(user.role);
}

// GET /members
async function index(req, res) {
  try {
    const q = (req.query.q || '').trim();
    const tier = (req.query.tier || '').trim();
    const page = parseInt(req.query.page) || 1;

    const [list, tiers, stats] = await Promise.all([
      memberModel.getAll({ q, tier, page, limit: 12 }),
      memberModel.getTiers(),
      canSeeStats(req.session.user) ? memberModel.getStats() : null,
    ]);

    return res.render('members/index', {
      title: 'Hội viên',
      user: req.session.user,
      ...list,
      tiers,
      stats,
      q,
      tier,
      canSeeStats: canSeeStats(req.session.user),
      errors: null,
    });
  } catch (err) {
    console.error('Members index error:', err);
    return res.status(500).render('errors/500', {
      title: 'Lỗi hội viên',
      user: req.session.user,
      error: { message: err.message },
    });
  }
}

// GET /members/new
async function showCreateForm(req, res) {
  const tiers = await memberModel.getTiers();
  return res.render('members/form', {
    title: 'Thêm hội viên',
    user: req.session.user,
    member: { CustomerName: '', Phone: '', Birthday: '', Email: '', Address: '', MemberNote: '', Status: 'Active' },
    tiers,
    errors: null,
    isEdit: false,
  });
}

// POST /members
async function create(req, res) {
  try {
    const id = await memberModel.create(req.body);
    req.flash('success', `Đã tạo hội viên ${req.body.CustomerName.trim()}. Hạng khởi điểm: Đồng.`);
    return res.redirect('/members/' + id);
  } catch (err) {
    const tiers = await memberModel.getTiers();
    return res.status(400).render('members/form', {
      title: 'Thêm hội viên',
      user: req.session.user,
      member: req.body,
      tiers,
      errors: err.validation || [err.message],
      isEdit: false,
    });
  }
}

// GET /members/:id
async function show(req, res) {
  try {
    const member = await memberModel.getById(parseInt(req.params.id));
    if (!member) {
      return res.status(404).render('errors/404', {
        title: 'Không tìm thấy hội viên', user: req.session.user, url: req.url,
      });
    }
    const tiers = await memberModel.getTiers();
    return res.render('members/detail', {
      title: 'Hội viên ' + member.CustomerName,
      user: req.session.user,
      member,
      tiers,
      errors: null,
    });
  } catch (err) {
    console.error('Member detail error:', err);
    return res.status(500).render('errors/500', {
      title: 'Lỗi hội viên', user: req.session.user, error: { message: err.message },
    });
  }
}

// POST /members/:id/edit
async function update(req, res) {
  const id = parseInt(req.params.id);
  try {
    await memberModel.update(id, req.body);
    req.flash('success', 'Đã cập nhật thông tin hội viên.');
    return res.redirect('/members/' + id);
  } catch (err) {
    const member = await memberModel.getById(id);
    const tiers = await memberModel.getTiers();
    return res.status(400).render('members/detail', {
      title: 'Hội viên ' + (member ? member.CustomerName : ''),
      user: req.session.user,
      member: { ...member, ...req.body },
      tiers,
      errors: err.validation || [err.message],
    });
  }
}

// POST /api/members — lưu hội viên mới ngay từ form tạo đơn (JSON)
async function createApi(req, res) {
  try {
    const id = await memberModel.create(req.body || {});
    const member = await memberModel.getById(id);
    return res.json({
      ok: true,
      member: {
        id: member.CustomerID,
        name: member.CustomerName,
        phone: member.Phone,
        birthday: member.Birthday,
        tier: member.TierName,
        tierCode: member.TierCode,
        discount: member.TierDiscount,
        points: member.LoyaltyPoints,
        spent: member.TotalSpent,
        perks: member.TierPerks,
        birthdayToday: member.IsBirthdayToday,
        orders: member.OrderCount,
      },
    });
  } catch (err) {
    console.error('Create member API error:', err.message);
    return res.status(400).json({
      ok: false,
      errors: err.validation || [err.message],
    });
  }
}

// GET /api/members/lookup?phone=...  (dùng cho form tạo đơn)
async function lookup(req, res) {
  try {
    const phone = (req.query.phone || '').trim();
    if (!phone) return res.json({ found: false });
    const member = await memberModel.getByPhone(phone);
    if (!member) return res.json({ found: false });
    return res.json({
      found: true,
      member: {
        id: member.CustomerID,
        name: member.CustomerName,
        phone: member.Phone,
        birthday: member.Birthday,
        tier: member.TierName,
        tierCode: member.TierCode,
        discount: member.TierDiscount,
        points: member.LoyaltyPoints,
        spent: member.TotalSpent,
        perks: member.TierPerks,
        birthdayToday: member.IsBirthdayToday,
        orders: member.OrderCount,
      },
    });
  } catch (err) {
    console.error('Member lookup error:', err);
    return res.status(500).json({ found: false, error: err.message });
  }
}

module.exports = { index, showCreateForm, create, createApi, show, update, lookup };
