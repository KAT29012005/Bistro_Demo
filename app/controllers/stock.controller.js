// ============================================================
// controllers/stock.controller.js
// Kho nguyên liệu: Cashier chỉ xem, Manager được tạo phiếu nhập + nhận hàng
// ============================================================
const stockModel = require('../models/stock.model');

async function index(req, res) {
  try {
    const lowOnly = req.query.low === '1';
    const [ingredients, suppliers, purchaseOrders] = await Promise.all([
      stockModel.getAllIngredients({ lowOnly }),
      stockModel.getSuppliers(),
      stockModel.getPurchaseOrders(15),
    ]);

    // Đính chi tiết nguyên liệu của từng phiếu để hiện trong danh sách
    const poIds = purchaseOrders.map(p => p.POID);
    const poLines = await stockModel.getPurchaseOrderLines(poIds);
    for (const po of purchaseOrders) {
      po.Lines = poLines.get(po.POID) || [];
      po.TotalQuantity = po.Lines.reduce((s, l) => s + l.QuantityOrdered, 0);
    }

    const summary = {
      total: ingredients.length,
      critical: ingredients.filter(i => i.StockStatus === 'CRITICAL').length,
      warning: ingredients.filter(i => i.StockStatus === 'WARNING').length,
      pendingPOs: purchaseOrders.filter(p => p.Status === 'Pending' || p.Status === 'Approved').length,
      stockValue: ingredients.reduce((s, i) => s + Number(i.StockQuantity) * Number(i.UnitCost), 0),
    };

    res.render('stock/list', {
      title: 'Kho nguyên liệu',
      user: req.session.user,
      canManage: req.session.user.role === 'Manager',
      ingredients,
      suppliers,
      purchaseOrders,
      summary,
      lowOnly,
      errors: null,
    });
  } catch (err) {
    console.error('Stock index error:', err);
    res.status(500).render('errors/500', {
      title: 'Lỗi', user: req.session.user, error: { message: err.message },
    });
  }
}

async function restock(req, res) {
  const body = req.body || {};
  const rawLines = Array.isArray(body.Lines) ? body.Lines : [];
  const Lines = rawLines
    .filter(l => l && l.IngredientID)
    .map(l => ({
      IngredientID: l.IngredientID,
      Quantity: l.Quantity,
      UnitCost: l.UnitCost,
    }));

  try {
    const result = await stockModel.createPurchaseOrder({
      SupplierID: body.SupplierID,
      CreatedBy: req.session.user.employeeId,
      ExpectedDate: body.ExpectedDate || null,
      Note: (body.Note || '').trim() || null,
      Lines,
    });

    req.flash('success', `Đã tạo phiếu nhập ${result.code || '#' + result.poId} — chờ nhận hàng để cộng tồn kho.`);
    res.redirect('/stock');
  } catch (err) {
    const [ingredients, suppliers, purchaseOrders] = await Promise.all([
      stockModel.getAllIngredients({ lowOnly: false }),
      stockModel.getSuppliers(),
      stockModel.getPurchaseOrders(15),
    ]);
    const poLines = await stockModel.getPurchaseOrderLines(purchaseOrders.map(p => p.POID));
    for (const po of purchaseOrders) {
      po.Lines = poLines.get(po.POID) || [];
      po.TotalQuantity = po.Lines.reduce((s, l) => s + l.QuantityOrdered, 0);
    }
    const message = err.validation ? err.validation.join('; ') : err.message;
    res.status(400).render('stock/list', {
      title: 'Kho nguyên liệu',
      user: req.session.user,
      canManage: true,
      ingredients,
      suppliers,
      purchaseOrders,
      summary: {
        total: ingredients.length,
        critical: ingredients.filter(i => i.StockStatus === 'CRITICAL').length,
        warning: ingredients.filter(i => i.StockStatus === 'WARNING').length,
        pendingPOs: purchaseOrders.filter(p => p.Status === 'Pending' || p.Status === 'Approved').length,
        stockValue: ingredients.reduce((s, i) => s + Number(i.StockQuantity) * Number(i.UnitCost), 0),
      },
      lowOnly: false,
      errors: [message],
    });
  }
}

async function receive(req, res) {
  const id = parseInt(req.params.id);
  try {
    const po = await stockModel.receivePurchaseOrder(id);
    req.flash('success', `Đã nhận hàng cho phiếu ${po.POCode} và cộng vào tồn kho.`);
  } catch (err) {
    console.error('Receive PO error:', err);
    req.flash('danger', 'Không nhận được phiếu nhập: ' + err.message);
  }
  res.redirect('/stock');
}

module.exports = { index, restock, receive };
