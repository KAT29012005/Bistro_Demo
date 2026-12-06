// ============================================================
// controllers/order.controller.js
// Quản lý đơn hàng - Phần 3.3 (màn hình ≥2 bảng)
// ============================================================
const orderModel = require('../models/order.model');
const memberModel = require('../models/member.model');
const { buildTransferQR } = require('../config/payment.util');

function isManagerRole(role) {
  return role === 'Manager' || role === 'Owner' || role === 'Admin';
}

// Mỗi vai trò chỉ được chuyển món sang những trạng thái thuộc nghiệp vụ của mình
const LINE_STATUS_BY_ROLE = {
  Kitchen: ['Cooking', 'Ready'], // xác nhận đơn + báo món xong
  Waiter: ['Served'],            // bê món ra bàn
  Manager: ['Pending', 'Cooking', 'Ready', 'Served'],
};

// GET /orders - danh sách đơn
async function index(req, res) {
  try {
    const filters = {
      status: req.query.status || null,
      customer_id: req.query.customer_id || null,
      page: parseInt(req.query.page) || 1,
      limit: 15,
    };
    const [{ orders, total, page, totalPages }, counts] = await Promise.all([
      orderModel.getAll(filters),
      orderModel.getStatusCounts(),
    ]);

    // Bảng dọn dữ liệu theo tháng chỉ dành cho quản lý / chủ doanh nghiệp
    let purge = null;
    if (isManagerRole(req.session.user.role)) {
      const now = new Date();
      const pm = parseInt(req.query.pm) || now.getMonth() + 1;
      const py = parseInt(req.query.py) || now.getFullYear();
      purge = await orderModel.previewPurge(pm, py);
    }

    res.render('orders/list', {
      title: 'Danh sách đơn hàng',
      user: req.session.user,
      orders,
      filters,
      counts,
      purge,
      isManager: isManagerRole(req.session.user.role),
      // Thu ngân cũng dọn được đơn đã đóng (đã thanh toán / đã huỷ)
      canDelete: ['Manager', 'Owner', 'Admin', 'Cashier'].includes(req.session.user.role),
      pagination: { total, page, totalPages, limit: filters.limit },
      query: req.query,
    });
  } catch (err) {
    console.error('Orders index error:', err);
    res.status(500).render('errors/500', {
      title: 'Lỗi', user: req.session.user,
      error: { message: err.message },
    });
  }
}

// GET /orders/:id - chi tiết đơn
async function show(req, res) {
  try {
    const id = parseInt(req.params.id);
    const order = await orderModel.getById(id);
    if (!order) {
      return res.status(404).render('errors/404', {
        title: 'Không tìm thấy', user: req.session.user, url: req.url,
      });
    }
    const promotions = await orderModel.getAvailablePromotions(Number(order.TotalAmount));

    // Hoá đơn chuyển khoản chưa thu tiền -> hiện luôn mã QR trong trang chi tiết
    let transferQR = null;
    if (order.Invoice && order.Invoice.PaymentStatus === 'Unpaid' && order.Invoice.PaymentMethod === 'Transfer') {
      transferQR = await buildTransferQR({
        invoiceNumber: order.Invoice.InvoiceNumber,
        amount: order.Invoice.FinalAmount,
      });
    }

    res.render('orders/detail', {
      title: 'Đơn hàng #' + (order.OrderNo || id),
      user: req.session.user,
      order,
      promotions,
      transferQR,
      isManager: isManagerRole(req.session.user.role),
    });
  } catch (err) {
    console.error('Order show error:', err);
    res.status(500).render('errors/500', {
      title: 'Lỗi', user: req.session.user,
      error: { message: err.message },
    });
  }
}

// GET /orders/create - form tạo đơn
async function showCreateForm(req, res) {
  try {
    const [customers, tables, waiters, menuItems] = await Promise.all([
      orderModel.getAllCustomers(),
      orderModel.getAllTables(),
      orderModel.getAllWaiters(),
      orderModel.getAvailableMenuItems(),
    ]);
    res.render('orders/form', {
      title: 'Tạo đơn mới',
      user: req.session.user,
      customers, tables, waiters, menuItems,
      errors: null,
    });
  } catch (err) {
    console.error('Show create order form error:', err);
    res.redirect('/orders');
  }
}

// POST /orders/create - xử lý tạo đơn
async function create(req, res) {
  const { CustomerID, TableID, WaiterID, Note, Items } = req.body;
  const newName = (req.body.NewCustomerName || '').trim();
  const newPhone = String(req.body.NewCustomerPhone || '').replace(/[^0-9+]/g, '');
  const newBirthday = req.body.NewCustomerBirthday || null;

  // Validate
  const errors = [];
  if (!CustomerID && newPhone && newPhone.length < 9) {
    errors.push('Số điện thoại hội viên phải từ 9 số');
  }
  if (!CustomerID && newName && !newPhone) {
    errors.push('Khách hàng mới cần có số điện thoại để tạo hội viên');
  }
  if (!Items || !Array.isArray(Items) || Items.length === 0) {
    errors.push('Đơn hàng phải có ít nhất 1 món');
  } else {
    Items.forEach((it, idx) => {
      const qty = parseInt(it.Quantity);
      if (!it.ItemID) errors.push(`Dòng ${idx+1}: thiếu món`);
      if (isNaN(qty) || qty <= 0 || qty > 1000) errors.push(`Dòng ${idx+1}: số lượng không hợp lệ`);
      if (it.Note && it.Note.length > 255) errors.push(`Dòng ${idx+1}: ghi chú món tối đa 255 ký tự`);
    });
  }

  if (errors.length > 0) {
    const [customers, tables, waiters, menuItems] = await Promise.all([
      orderModel.getAllCustomers(),
      orderModel.getAllTables(),
      orderModel.getAllWaiters(),
      orderModel.getAvailableMenuItems(),
    ]);
    return res.render('orders/form', {
      title: 'Tạo đơn mới',
      user: req.session.user,
      customers, tables, waiters, menuItems,
      errors,
    });
  }

  try {
    // Khách hàng: chọn hội viên có sẵn, hoặc tra theo SĐT, hoặc tạo hội viên mới
    let customerId = CustomerID ? parseInt(CustomerID) : null;
    if (!customerId && newPhone) {
      const found = await memberModel.getByPhone(newPhone);
      if (found) {
        customerId = found.CustomerID;
      } else if (newName) {
        customerId = await memberModel.create({
          CustomerName: newName,
          Phone: newPhone,
          Birthday: newBirthday,
        });
      }
    }

    // Build Lines array with current price
    const menu = await orderModel.getAvailableMenuItems();
    const Lines = [];
    for (const it of Items) {
      if (!it.ItemID) continue;
      const menuItem = menu.find(m => m.ItemID == it.ItemID);
      Lines.push({
        ItemID: parseInt(it.ItemID),
        Quantity: parseInt(it.Quantity),
        UnitPrice: menuItem ? menuItem.Price : 0,
        Note: (it.Note || '').trim() || null,
      });
    }
    const orderId = await orderModel.create({
      CustomerID: customerId,
      TableID: TableID || null,
      WaiterID: WaiterID || null,
      Note: Note || null,
      Lines,
    });
    req.flash(
      'success',
      `Đã tạo đơn #${orderId}. Món mới ở trạng thái “Chưa xác nhận”.` +
        (customerId ? ' Khách đã được gắn vào hồ sơ hội viên để tích điểm.' : '')
    );
    res.redirect('/orders/' + orderId);
  } catch (err) {
    console.error('Create order error:', err);
    const [customers, tables, waiters, menuItems] = await Promise.all([
      orderModel.getAllCustomers(),
      orderModel.getAllTables(),
      orderModel.getAllWaiters(),
      orderModel.getAvailableMenuItems(),
    ]);
    res.render('orders/form', {
      title: 'Tạo đơn mới',
      user: req.session.user,
      customers, tables, waiters, menuItems,
      errors: [err.message],
    });
  }
}

// POST /orders/:id/status - cập nhật trạng thái đơn (Manager)
async function updateStatus(req, res) {
  try {
    const id = parseInt(req.params.id);
    const { status, note } = req.body;
    await orderModel.updateStatus(id, status, note);
    req.flash('success', `Đã cập nhật trạng thái đơn #${id}.`);
    res.redirect('/orders/' + id);
  } catch (err) {
    console.error('Update status error:', err);
    req.flash('danger', 'Không cập nhật được trạng thái: ' + err.message);
    res.redirect('/orders/' + req.params.id);
  }
}

// Chỉ cho phép quay lại đường dẫn nội bộ
function safeReturn(value, fallback) {
  if (typeof value === 'string' && value.startsWith('/') && !value.startsWith('//')) return value;
  return fallback;
}

// POST /orders/:id/lines/:lineNo/status
// Bếp xác nhận/hoàn tất món, phục vụ bê ra, quản lý xử lý mọi trạng thái
async function updateLineStatus(req, res) {
  const id = parseInt(req.params.id);
  const lineNo = parseInt(req.params.lineNo);
  const status = req.body.status;
  const role = req.session.user.role;
  const backTo = safeReturn(req.body.returnTo, '/orders/' + id);

  const allowed = LINE_STATUS_BY_ROLE[role] || [];
  if (!allowed.includes(status)) {
    req.flash('danger', 'Vai trò của bạn không được chuyển món sang trạng thái này.');
    return res.redirect(backTo);
  }

  try {
    // Bếp chỉ nhận món ăn, pha chế chỉ nhận đồ uống
    if (role === 'Kitchen') {
      const line = await orderModel.getLineStation(id, lineNo);
      if (!line) throw new Error('Dòng món không tồn tại');
      const station = await orderModel.getStaffStation(req.session.user.employeeId);
      if (station && line.Station !== station) {
        const mine = station === 'Bar' ? 'quầy pha chế' : 'bếp';
        const item = line.Station === 'Bar' ? 'đồ uống (quầy pha chế)' : 'món ăn (bếp)';
        throw new Error(
          `“${line.ItemName}” thuộc ${item} — bộ phận ${mine} của bạn không được nhận món này.`
        );
      }
    }

    await orderModel.updateLineStatus(id, lineNo, status);
    req.flash('success', `Đơn #${id} · món #${lineNo}: đã chuyển sang trạng thái mới.`);
  } catch (err) {
    console.error('Update line status error:', err);
    req.flash('danger', err.message);
  }
  res.redirect(backTo);
}

// POST /orders/:id/claim — waiter tự nhận đơn chưa chỉ định
async function claim(req, res) {
  const id = parseInt(req.params.id);
  try {
    const result = await orderModel.claimOrder(id, req.session.user.employeeId);
    req.flash(
      'success',
      result.alreadyMine
        ? `Đơn #${id} vốn đã do bạn phụ trách.`
        : `Bạn đã nhận đơn #${id}. Các nhân viên phục vụ khác không thể nhận đơn này nữa.`
    );
  } catch (err) {
    req.flash('danger', err.message);
  }
  return res.redirect('/orders/' + id);
}

// POST /orders/purge — xoá đơn đã thanh toán / đã huỷ của một tháng
async function purge(req, res) {
  const now = new Date();
  const month = Math.min(12, Math.max(1, parseInt(req.body.month) || now.getMonth() + 1));
  const year = Math.min(2100, Math.max(2000, parseInt(req.body.year) || now.getFullYear()));
  try {
    const result = await orderModel.purgeOrders(month, year);
    req.flash(
      'success',
      result.deleted > 0
        ? `Đã xoá ${result.deleted} đơn và ${result.invoices} hoá đơn của tháng ${month}/${year}.`
        : `Tháng ${month}/${year} không có đơn đã thanh toán hoặc đã huỷ để xoá.`
    );
  } catch (err) {
    console.error('Purge orders error:', err);
    req.flash('danger', 'Không xoá được dữ liệu: ' + err.message);
  }
  return res.redirect(`/orders?pm=${month}&py=${year}`);
}

// POST /orders/:id/delete — xoá một đơn đã đóng
async function remove(req, res) {
  const id = parseInt(req.params.id);
  try {
    const order = await orderModel.deleteOrder(id);
    req.flash('success', `Đã xoá đơn #${order.OrderNo || id} khỏi hệ thống.`);
    return res.redirect('/orders');
  } catch (err) {
    req.flash('danger', 'Không xoá được đơn: ' + err.message);
    return res.redirect('/orders/' + id);
  }
}

function shortfallNote(shortfalls) {
  if (!shortfalls || shortfalls.length === 0) return '';
  const list = shortfalls
    .map(s => `${s.IngredientName} thiếu ${s.Missing} ${s.Unit}`)
    .join(', ');
  return ` Lưu ý tồn kho: ${list} (đã trừ về 0).`;
}

// POST /orders/:id/checkout - thu ngân thanh toán (tạo hoá đơn)
async function checkout(req, res) {
  const id = parseInt(req.params.id);
  const paymentMethod = req.body.PaymentMethod || 'Cash';

  try {
    const promoCode1 = (req.body.PromoCode1 || '').trim();
    const promoCode2 = (req.body.PromoCode2 || '').trim();
    const result = await orderModel.checkout(
      id,
      req.session.user.employeeId,
      paymentMethod,
      [promoCode1, promoCode2].filter(Boolean)
    );
    const amount = Number(result.finalAmount).toLocaleString('vi-VN') + ' ₫';

    if (paymentMethod === 'Transfer') {
      req.flash(
        'success',
        `Đã xuất hoá đơn ${result.invoiceNumber} — ${amount}. Chờ khách chuyển khoản, sau đó bấm “Xác nhận đã nhận tiền”.`
      );
    } else {
      const promos = result.appliedPromotions || [];
      const notes = [];
      if (result.tierDiscount > 0) {
        notes.push(`ưu đãi hạng ${result.memberInfo ? result.memberInfo.TierName : 'hội viên'} -${Number(result.tierDiscount).toLocaleString('vi-VN')} ₫`);
      }
      if (result.birthdayDiscount > 0) {
        notes.push(`quà sinh nhật -${Number(result.birthdayDiscount).toLocaleString('vi-VN')} ₫`);
      }
      if (promos.length) {
        notes.push(`${promos.length} mã ưu đãi`);
      }
      const promoNote = notes.length
        ? ` Giảm ${Number(result.discount).toLocaleString('vi-VN')} ₫ gồm ${notes.join(' · ')}.`
        : '';
      const pointNote = result.membership
        ? ` Hội viên được cộng ${result.membership.gained} điểm${result.membership.upgraded ? ' và nâng hạng' : ''}.`
        : '';
      req.flash(
        'success',
        `Đã thu tiền mặt ${amount} — hoá đơn ${result.invoiceNumber}.` +
          promoNote + pointNote + shortfallNote(result.shortfalls)
      );
    }
    return res.redirect('/orders/' + id + '/invoice');
  } catch (err) {
    console.error('Checkout error:', err);
    req.flash('danger', 'Không thanh toán được: ' + err.message);
    return res.redirect('/orders/' + id);
  }
}

// POST /orders/:id/confirm-payment - xác nhận khách đã chuyển khoản
async function confirmPayment(req, res) {
  const id = parseInt(req.params.id);
  try {
    const result = await orderModel.confirmTransfer(id, req.session.user.employeeId);
    const pointNote = result.membership
      ? ` Hội viên được cộng ${result.membership.gained} điểm${result.membership.upgraded ? ' và nâng hạng' : ''}.`
      : '';
    req.flash(
      'success',
      `Đã xác nhận chuyển khoản cho hoá đơn ${result.invoiceNumber} — đơn #${id} hoàn tất.` +
        pointNote + shortfallNote(result.shortfalls)
    );
  } catch (err) {
    console.error('Confirm transfer error:', err);
    req.flash('danger', 'Không xác nhận được thanh toán: ' + err.message);
    return res.redirect('/orders/' + id);
  }
  res.redirect('/orders/' + id + '/invoice');
}

// GET /orders/:id/invoice - bill để in (kèm QR nếu chuyển khoản)
async function invoice(req, res) {
  const id = parseInt(req.params.id);
  try {
    const inv = await orderModel.getInvoiceForOrder(id);
    if (!inv) {
      req.flash('danger', 'Đơn hàng chưa có hoá đơn.');
      return res.redirect('/orders/' + id);
    }

    let transferQR = null;
    if (inv.PaymentMethod === 'Transfer') {
      transferQR = await buildTransferQR({
        invoiceNumber: inv.InvoiceNumber,
        amount: inv.FinalAmount,
      });
    }

    res.render('orders/invoice', {
      title: 'Hoá đơn ' + inv.InvoiceNumber,
      user: req.session.user,
      invoice: inv,
      transferQR,
    });
  } catch (err) {
    console.error('Invoice view error:', err);
    res.status(500).render('errors/500', {
      title: 'Lỗi', user: req.session.user, error: { message: err.message },
    });
  }
}

// POST /orders/:id/cancel - quản lý huỷ đơn qua sp_cancel_order
async function cancel(req, res) {
  const id = parseInt(req.params.id);
  try {
    const message = await orderModel.cancelOrder(id, req.body.reason);
    const level = /thành công/i.test(message) ? 'success' : 'danger';
    req.flash(level, message);
  } catch (err) {
    console.error('Cancel order error:', err);
    req.flash('danger', 'Không huỷ được đơn: ' + err.message);
  }
  res.redirect('/orders/' + id);
}

module.exports = {
  index,
  show,
  showCreateForm,
  create,
  updateStatus,
  updateLineStatus,
  claim,
  purge,
  remove,
  checkout,
  confirmPayment,
  invoice,
  cancel,
};
