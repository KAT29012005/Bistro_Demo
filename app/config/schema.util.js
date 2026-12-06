// ============================================================
// config/schema.util.js
// Hỏi metadata của CSDL để biết một trigger đã tồn tại hay chưa.
//
// Lý do: các trigger sinh mã (InvoiceNumber, POCode) và trigger cộng tồn kho
// cần quyền SUPER (log_bin_trust_function_creators) nên có môi trường chưa
// tạo được. Ứng dụng phải chạy đúng trong cả hai trường hợp:
//   - Trigger có mặt  -> để CSDL tự sinh mã / tự cộng tồn kho.
//   - Trigger vắng mặt -> ứng dụng sinh mã và cộng tồn kho trong transaction.
// Nếu làm ngược lại sẽ bị lỗi NOT NULL hoặc cộng tồn kho hai lần.
// ============================================================
const db = require('./db.config');

const TTL_MS = 30 * 1000;
const cache = new Map();

async function hasTrigger(name) {
  const cached = cache.get(name);
  const now = Date.now();
  if (cached && now - cached.at < TTL_MS) return cached.value;

  const [rows] = await db.query(
    `SELECT COUNT(*) AS c
       FROM information_schema.TRIGGERS
      WHERE TRIGGER_SCHEMA = DATABASE() AND TRIGGER_NAME = ?`,
    [name]
  );
  const value = rows[0].c > 0;
  cache.set(name, { value, at: now });
  return value;
}

// Định dạng ngày cho phần số của mã hoá đơn: INV + yyyymmdd + NNN
function datePart(date = new Date()) {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}${m}${d}`;
}

module.exports = { hasTrigger, datePart };
