// ============================================================
// controllers/table.controller.js
// Trang "Sơ đồ bàn" — mọi vai trò đều xem được.
// Mỗi khu vực là một tab riêng; chỉ Main Hall có sân khấu,
// các khu vực khác có bối cảnh riêng (sân vườn, piano, quầy bar...).
// Quản lý / thu ngân có thể đặt bàn, trả bàn và thêm bàn mới.
// ============================================================
const tableModel = require('../models/table.model');

function canManageTables(user) {
  return user && (user.role === 'Manager' || user.role === 'Cashier' || user.role === 'Admin' || user.role === 'Owner');
}

function isManager(user) {
  return user && (user.role === 'Manager' || user.role === 'Owner' || user.role === 'Admin');
}

async function index(req, res) {
  try {
    const { zones, totals } = await tableModel.getFloorPlan();
    const activeZoneId = zones.find(z => z.Tables.length > 0)?.ZoneID || zones[0]?.ZoneID || null;

    return res.render('tables/index', {
      title: 'Sơ đồ bàn',
      user: req.session.user,
      zones,
      totals,
      activeZoneId,
      canManageTables: canManageTables(req.session.user),
      isManager: isManager(req.session.user),
    });
  } catch (err) {
    console.error('Floor plan error:', err);
    return res.status(500).render('errors/500', {
      title: 'Lỗi sơ đồ bàn',
      user: req.session.user,
      error: { message: err.message },
    });
  }
}

async function createTable(req, res) {
  try {
    const result = await tableModel.createTable({
      ZoneID: req.body.ZoneID,
      TableNumber: req.body.TableNumber,
      Capacity: req.body.Capacity,
    });
    req.flash('success', `Đã thêm bàn ${result.number}.`);
  } catch (err) {
    req.flash('danger', 'Không thêm được bàn: ' + err.message);
  }
  return res.redirect('/tables');
}

async function book(req, res) {
  const id = parseInt(req.params.id);
  try {
    const number = await tableModel.bookTable(id, {
      name: req.body.BookingName,
      phone: req.body.BookingPhone,
      at: req.body.BookingAt,
      guests: req.body.BookingGuests,
      note: req.body.BookingNote,
    });
    req.flash('success', `Đã ghi nhận đặt bàn ${number} cho ${req.body.BookingName}.`);
  } catch (err) {
    req.flash('danger', 'Không đặt được bàn: ' + err.message);
  }
  return res.redirect('/tables');
}

async function release(req, res) {
  const id = parseInt(req.params.id);
  try {
    const number = await tableModel.releaseTable(id);
    req.flash('success', `Đã trả bàn ${number} về trạng thái trống.`);
  } catch (err) {
    req.flash('danger', 'Không trả được bàn: ' + err.message);
  }
  return res.redirect('/tables');
}

// GET /tables/:id/pending-lines — JSON cho hộp thoại "Xem món đang chờ"
async function pendingLines(req, res) {
  try {
    const data = await tableModel.getPendingLines(parseInt(req.params.id));
    return res.json({ ok: true, ...data });
  } catch (err) {
    console.error('Pending lines error:', err);
    return res.status(500).json({ ok: false, message: err.message });
  }
}

// POST /tables/:id/delete — chỉ quản lý / chủ doanh nghiệp
async function removeTable(req, res) {
  const id = parseInt(req.params.id);
  try {
    const number = await tableModel.deleteTable(id);
    req.flash('success', `Đã xoá bàn ${number} khỏi sơ đồ.`);
  } catch (err) {
    req.flash('danger', 'Không xoá được bàn: ' + err.message);
  }
  return res.redirect('/tables');
}

module.exports = { index, createTable, book, release, removeTable, pendingLines };
