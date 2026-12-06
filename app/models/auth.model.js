// ============================================================
// models/auth.model.js
// Model xác thực đăng nhập
// ============================================================
const db = require('../config/db.config');

// Lấy thông tin user theo username
async function getByUsername(username) {
  const [rows] = await db.query(
    `SELECT u.AccountID, u.EmployeeID, u.Username, u.PasswordHash, u.Role, u.IsActive,
            e.FullName, e.EmployeeCode, e.Status AS EmployeeStatus
     FROM USER_ACCOUNT u
     JOIN EMPLOYEE e ON e.EmployeeID = u.EmployeeID
     WHERE u.Username = ? AND u.IsActive = 1 AND e.Status = 'Active'`,
    [username]
  );
  return rows[0] || null;
}

// Cập nhật LastLogin
async function updateLastLogin(accountId) {
  await db.query(
    'UPDATE USER_ACCOUNT SET LastLogin = NOW() WHERE AccountID = ?',
    [accountId]
  );
}

module.exports = { getByUsername, updateLastLogin };
