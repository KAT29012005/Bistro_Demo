// ============================================================
// models/settings.model.js
// Cấu hình hệ thống + liên hệ developer (chỉ Manager sửa)
// Lưu dạng key-value trong bảng SYSTEM_SETTING.
// ============================================================
const db = require('../config/db.config');

const FIELDS = [
  'dev1_name', 'dev1_role', 'dev1_phone', 'dev1_email',
  'dev2_name', 'dev2_role', 'dev2_phone', 'dev2_email',
  'dev_note', 'shop_hotline', 'shop_address',
];

async function getAll() {
  const [rows] = await db.query('SELECT SettingKey, SettingValue FROM SYSTEM_SETTING');
  const map = {};
  for (const row of rows) map[row.SettingKey] = row.SettingValue || '';
  const settings = {};
  for (const key of FIELDS) settings[key] = map[key] || '';
  return settings;
}

async function update(data) {
  const entries = FIELDS.map(key => [key, String(data[key] || '').trim()]);
  for (const [key, value] of entries) {
    if (value.length > 500) throw new Error(`Giá trị của “${key}” quá dài (tối đa 500 ký tự)`);
  }

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();
    for (const [key, value] of entries) {
      await conn.query(
        `INSERT INTO SYSTEM_SETTING (SettingKey, SettingValue)
         VALUES (?, ?)
         ON DUPLICATE KEY UPDATE SettingValue = VALUES(SettingValue)`,
        [key, value]
      );
    }
    await conn.commit();
    return true;
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

module.exports = { getAll, update, FIELDS };
