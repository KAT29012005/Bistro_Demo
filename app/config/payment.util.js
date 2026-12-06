// ============================================================
// config/payment.util.js
// Sinh mã QR chuyển khoản theo chuẩn VietQR (EMVCo) và ảnh QR.
//
// Cấu hình trong .env (không bắt buộc khi chỉ dùng tiền mặt):
//   BANK_ID          - mã BIN ngân hàng, vd 970436 (Vietcombank)
//   BANK_ACCOUNT_NO  - số tài khoản nhận tiền
//   BANK_ACCOUNT_NAME- tên chủ tài khoản (hiển thị trên bill)
//
// Nếu chưa cấu hình, buildTransferQR() trả configured = false và
// hoá đơn hiển thị số tiền + nội dung chuyển khoản thay cho ảnh QR.
// ============================================================
const QRCode = require('qrcode');

function tlv(id, value) {
  const v = String(value);
  return id + String(v.length).padStart(2, '0') + v;
}

// CRC16-CCITT (0xFFFF, đa thức 0x1021) — chuẩn trường 63 của EMVCo
function crc16(input) {
  let crc = 0xffff;
  for (let i = 0; i < input.length; i++) {
    crc ^= input.charCodeAt(i) << 8;
    for (let bit = 0; bit < 8; bit++) {
      crc = crc & 0x8000 ? ((crc << 1) ^ 0x1021) & 0xffff : (crc << 1) & 0xffff;
    }
  }
  return crc.toString(16).toUpperCase().padStart(4, '0');
}

// Nội dung chuyển khoản: chỉ chữ/số, tối đa 25 ký tự theo khuyến nghị Napas
function transferContent(invoiceNumber) {
  return `TT ${invoiceNumber}`.replace(/[^A-Za-z0-9 ]/g, '').slice(0, 25).trim();
}

function buildVietQRPayload({ bankId, accountNo, amount, content }) {
  const beneficiary =
    tlv('00', 'A000000727') +
    tlv('01', tlv('00', bankId) + tlv('01', accountNo)) +
    tlv('02', 'QRIBFTTA');

  let payload =
    tlv('00', '01') +
    tlv('01', '12') +
    tlv('38', beneficiary) +
    tlv('53', '704') +
    tlv('54', Number(amount).toFixed(0)) +
    tlv('58', 'VN');

  if (content) payload += tlv('62', tlv('08', content));
  payload += '6304';

  return payload + crc16(payload);
}

const BANK_NAMES = {
  '970407': 'Techcombank',
  '970436': 'Vietcombank',
  '970415': 'VietinBank',
  '970418': 'BIDV',
  '970405': 'Agribank',
  '970422': 'MB Bank',
  '970416': 'ACB',
  '970432': 'VPBank',
  '970423': 'TPBank',
  '970443': 'SHB',
  '970441': 'VIB',
  '970426': 'MSB',
  '970448': 'OCB',
  '970403': 'Sacombank',
  '970437': 'HDBank',
};

function bankConfig() {
  const bankId = (process.env.BANK_ID || '').trim();
  const accountNo = (process.env.BANK_ACCOUNT_NO || '').trim();
  const accountName = (process.env.BANK_ACCOUNT_NAME || '').trim();
  return {
    bankId,
    accountNo,
    accountName,
    bankName: BANK_NAMES[bankId] || 'Ngân hàng',
    configured: Boolean(bankId && accountNo),
  };
}

// Trả về thông tin chuyển khoản + ảnh QR (data URL) cho 1 hoá đơn
async function buildTransferQR({ invoiceNumber, amount }) {
  const config = bankConfig();
  const content = transferContent(invoiceNumber || '');
  const info = {
    ...config,
    content,
    amount: Number(amount) || 0,
    payload: null,
    dataUrl: null,
  };

  if (!config.configured || !info.amount) return info;

  info.payload = buildVietQRPayload({
    bankId: config.bankId,
    accountNo: config.accountNo,
    amount: info.amount,
    content,
  });

  info.dataUrl = await QRCode.toDataURL(info.payload, {
    errorCorrectionLevel: 'M',
    margin: 1,
    width: 320,
    color: { dark: '#1c1917', light: '#ffffff' },
  });

  return info;
}

module.exports = { buildTransferQR, transferContent, buildVietQRPayload, crc16, bankConfig };
