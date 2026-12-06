// ============================================================
// controllers/demo.controller.js
// Manager: nạp dữ liệu mẫu và reset dữ liệu để test lặp lại.
// ============================================================
const demoModel = require('../models/demo.model');

async function loadSample(req, res) {
  try {
    const result = await demoModel.loadSample();
    req.flash(
      'success',
      `Đã nạp dữ liệu mẫu: ${result.orders} đơn (${result.paid} đã thanh toán, ` +
      `${result.cancelled} đã huỷ, ${result.open} đang mở, ${result.served} đã phục vụ), ` +
      `${result.invoices} hoá đơn · ${result.members} hội viên ` +
      `(${result.upgradedMembers} đã lên hạng) · bù ${result.purchaseOrders} phiếu nhập.`
    );
  } catch (err) {
    console.error('Load sample data error:', err);
    req.flash('error', `Không nạp được dữ liệu mẫu: ${err.message}`);
  }
  res.redirect('/dashboard');
}

async function resetData(req, res) {
  try {
    await demoModel.resetData();
    req.flash('success', 'Đã reset dữ liệu: xoá toàn bộ đơn/hóa đơn, trả bàn và tồn kho về trạng thái gốc.');
  } catch (err) {
    console.error('Reset data error:', err);
    req.flash('error', `Không reset được dữ liệu: ${err.message}`);
  }
  res.redirect('/dashboard');
}

module.exports = { loadSample, resetData };
