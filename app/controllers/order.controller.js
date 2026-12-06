// ============================================================
// controllers/order.controller.js
// Quản lý đơn hàng - Phần 3.3 (màn hình ≥2 bảng)
// ============================================================
const orderModel = require('../models/order.model');
const { buildTransferQR } = require('../config/payment.util');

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

    res.render('orders/list', {
      title: 'Danh sách đơn hàng',
      user: req.session.user,
      orders,
      filters,
      counts,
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
    res.render('orders/detail', {
      title: 'Đơn hàng #' + (order.OrderNo || id),
      user: req.session.user,
      order,
      promotions,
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

  // Validate
  const errors = [];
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
    // Build Lines array with current price
    const Lines = [];
    for (const it of Items) {
      if (!it.ItemID) continue;
      const menuItem = (await orderModel.getAvailableMenuItems()).find(m => m.ItemID == it.ItemID);
      Lines.push({
        ItemID: parseInt(it.ItemID),
        Quantity: parseInt(it.Quantity),
        UnitPrice: menuItem ? menuItem.Price : 0,
        Note: (it.Note || '').trim() || null,
      });
    }
    const orderId = await orderModel.create({
      CustomerID: CustomerID || null,
      TableID: TableID || null,
      WaiterID: WaiterID || null,
      Note: Note || null,
      Lines,
    });
    req.flash('success', `Đã tạo đơn #${orderId}. Món mới ở trạng thái “Chưa xác nhận”.`);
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
    await orderModel.updateLineStatus(id, lineNo, status);
    req.flash('success', `Đơn #${id} · món #${lineNo}: đã chuyển sang trạng thái mới.`);
  } catch (err) {
    console.error('Update line status error:', err);
    req.flash('danger', 'Không cập nhật được trạng thái món: ' + err.message);
  }
  res.redirect(backTo);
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
      const promoNote = result.appliedPromotions && result.appliedPromotions.length
        ? ` Đã áp dụng ${result.appliedPromotions.length} ưu đãi, giảm ${Number(result.discount).toLocaleString('vi-VN')} ₫.`
        : '';
      req.flash('success', `Đã thu tiền mặt ${amount} — hoá đơn ${result.invoiceNumber}.` + promoNote + shortfallNote(result.shortfalls));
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
    req.flash(
      'success',
      `Đã xác nhận chuyển khoản cho hoá đơn ${result.invoiceNumber} — đơn #${id} hoàn tất.` +
        shortfallNote(result.shortfalls)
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
  checkout,
  confirmPayment,
  invoice,
  cancel,
};
