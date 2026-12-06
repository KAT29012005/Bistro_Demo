// ============================================================
// models/staff.model.js
// Quản lý nhân sự (chỉ Manager) — danh sách, xem, chỉnh sửa
// Chỉnh sửa gồm: thông tin cá nhân, lương, trạng thái, vai trò,
// và thuộc tính riêng của từng vai trò (ca làm / khu vực / phòng ban).
// ============================================================
const db = require('../config/db.config');
const crypto = require('crypto');

const ROLES = ['Manager', 'Cashier', 'Waiter', 'Kitchen'];
const EMP_STATUSES = ['Active', 'Inactive', 'OnLeave'];
const SHIFTS = ['Morning', 'Afternoon', 'Evening'];
const TERMINATION_REASONS = [
  'Nhân viên xin nghỉ việc',
  'Nhân viên bị sa thải',
  'Hết hợp đồng / mùa vụ',
  'Chuyển công tác',
  'Nghỉ hưu',
  'Khác',
];

function hashPassword(password) {
  return crypto.createHash('sha256').update(String(password)).digest('hex');
}

const SELECT_COLUMNS = `
  e.EmployeeID, e.EmployeeCode, e.FullName, e.Gender, e.DateOfBirth,
  e.Salary, e.HireDate, e.Status, e.SupervisorID,
  sup.FullName AS SupervisorName,
  u.AccountID, u.Username, u.Role AS AccountRole,
  u.IsActive AS AccountActive, u.LastLogin,
  m.Department, m.BonusRate, m.ManagedSince,
  c.Shift, c.CashierCode,
  w.ServiceArea, w.HourlyRate,
  k.KitchenStation, k.Shift AS KitchenShift,
  (SELECT at.ReasonCategory FROM ACCOUNT_TERMINATION at
    WHERE at.EmployeeID = e.EmployeeID
    ORDER BY at.TerminatedAt DESC LIMIT 1) AS TerminationReason,
  (SELECT at.ReasonDetail FROM ACCOUNT_TERMINATION at
    WHERE at.EmployeeID = e.EmployeeID
    ORDER BY at.TerminatedAt DESC LIMIT 1) AS TerminationDetail,
  (SELECT p.PhoneNumber FROM EMPLOYEE_PHONE p
    WHERE p.EmployeeID = e.EmployeeID
    ORDER BY p.IsPrimary DESC, p.PhoneType LIMIT 1) AS Phone,
  (SELECT COUNT(*) FROM WORK_SHIFT ws
    WHERE ws.EmployeeID = e.EmployeeID
      AND MONTH(ws.ShiftDate) = MONTH(CURDATE())
      AND YEAR(ws.ShiftDate) = YEAR(CURDATE())) AS ShiftsThisMonth
`;

function withRole(row) {
  if (!row) return null;
  let role = row.AccountRole;
  if (!role) {
    if (row.Department) role = 'Manager';
    else if (row.Shift) role = 'Cashier';
    else if (row.ServiceArea) role = 'Waiter';
    else if (row.KitchenStation !== undefined && row.KitchenStation !== null) role = 'Kitchen';
    else role = 'Staff';
  }
  return { ...row, Role: role, RoleLabel: {
    Manager: 'Quản lý', Cashier: 'Thu ngân', Waiter: 'Phục vụ',
    Kitchen: 'Bếp', Admin: 'Quản trị', Owner: 'Chủ doanh nghiệp',
  }[role] || role };
}

async function getAll() {
  const [rows] = await db.query(
    `SELECT ${SELECT_COLUMNS}
       FROM EMPLOYEE e
       LEFT JOIN USER_ACCOUNT u ON u.EmployeeID = e.EmployeeID
       LEFT JOIN MANAGER m      ON m.EmployeeID = e.EmployeeID
       LEFT JOIN CASHIER c      ON c.EmployeeID = e.EmployeeID
       LEFT JOIN WAITER w       ON w.EmployeeID = e.EmployeeID
       LEFT JOIN KITCHEN k      ON k.EmployeeID = e.EmployeeID
       LEFT JOIN EMPLOYEE sup   ON sup.EmployeeID = e.SupervisorID
      ORDER BY FIELD(u.Role, 'Owner', 'Manager', 'Cashier', 'Waiter', 'Kitchen', 'Admin'), e.FullName`
  );
  return rows.map(withRole);
}

async function getById(id) {
  const [rows] = await db.query(
    `SELECT ${SELECT_COLUMNS}
       FROM EMPLOYEE e
       LEFT JOIN USER_ACCOUNT u ON u.EmployeeID = e.EmployeeID
       LEFT JOIN MANAGER m      ON m.EmployeeID = e.EmployeeID
       LEFT JOIN CASHIER c      ON c.EmployeeID = e.EmployeeID
       LEFT JOIN WAITER w       ON w.EmployeeID = e.EmployeeID
       LEFT JOIN KITCHEN k      ON k.EmployeeID = e.EmployeeID
       LEFT JOIN EMPLOYEE sup   ON sup.EmployeeID = e.SupervisorID
      WHERE e.EmployeeID = ?`,
    [id]
  );
  return withRole(rows[0]);
}

// Danh sách để chọn "người phụ trách trực tiếp"
async function getSupervisorOptions(excludeId) {
  const [rows] = await db.query(
    `SELECT EmployeeID, FullName FROM EMPLOYEE
      WHERE Status = 'Active' AND EmployeeID <> ?
      ORDER BY FullName`,
    [excludeId]
  );
  return rows;
}

function validate(data) {
  const errors = [];
  if (!data.FullName || data.FullName.trim().length < 3) errors.push('Họ tên phải từ 3 ký tự');
  if (![...ROLES, 'Owner'].includes(data.Role)) errors.push('Vai trò không hợp lệ');
  if (!EMP_STATUSES.includes(data.Status)) errors.push('Trạng thái không hợp lệ');

  const salary = Number(data.Salary);
  if (!isFinite(salary) || salary <= 0) errors.push('Lương phải lớn hơn 0');
  if (salary > 50000000) errors.push('Lương không được vượt 50.000.000 ₫');

  if (data.Phone && !/^[0-9+\-\s().]{8,15}$/.test(data.Phone)) {
    errors.push('Số điện thoại không hợp lệ (8–15 ký tự số)');
  }

  if (data.Role === 'Cashier') {
    if (!SHIFTS.includes(data.Shift)) errors.push('Ca làm không hợp lệ');
  }
  if (data.Role === 'Waiter') {
    if (!data.ServiceArea || data.ServiceArea.trim().length < 2) errors.push('Khu vực phục vụ không hợp lệ');
    const rate = Number(data.HourlyRate);
    if (!isFinite(rate) || rate <= 0) errors.push('Lương giờ phải lớn hơn 0');
  }
  if (data.Role === 'Manager') {
    if (!data.Department || data.Department.trim().length < 2) errors.push('Phòng ban không hợp lệ');
    const bonus = Number(data.BonusRate);
    if (!isFinite(bonus) || bonus < 0 || bonus > 50) errors.push('Tỉ lệ thưởng phải trong khoảng 0–50%');
  }
  if (data.Role === 'Kitchen') {
    if (!data.KitchenStation || data.KitchenStation.trim().length < 2) {
      errors.push('Khu vực bếp không hợp lệ');
    }
    if (data.KitchenShift && !SHIFTS.includes(data.KitchenShift)) errors.push('Ca bếp không hợp lệ');
  }

  return errors;
}

// Sinh mã thu ngân kế tiếp (cột CASHIER.CashierCode NOT NULL UNIQUE)
async function nextCashierCode(conn) {
  const [rows] = await conn.query('SELECT COUNT(*) AS c FROM CASHIER');
  return 'CSH' + String(rows[0].c + 1).padStart(4, '0');
}

async function update(id, data, actor = {}) {
  const errors = validate(data);
  if (errors.length > 0) {
    const err = new Error(errors.join('; '));
    err.validation = errors;
    throw err;
  }

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    const [currentRows] = await conn.query(
      `SELECT u.Role AS AccountRole,
              m.EmployeeID AS IsManager,
              c.EmployeeID AS IsCashier,
              w.EmployeeID AS IsWaiter,
              k.EmployeeID AS IsKitchen
         FROM EMPLOYEE e
         LEFT JOIN USER_ACCOUNT u ON u.EmployeeID = e.EmployeeID
         LEFT JOIN MANAGER m      ON m.EmployeeID = e.EmployeeID
         LEFT JOIN CASHIER c      ON c.EmployeeID = e.EmployeeID
         LEFT JOIN WAITER w       ON w.EmployeeID = e.EmployeeID
         LEFT JOIN KITCHEN k      ON k.EmployeeID = e.EmployeeID
        WHERE e.EmployeeID = ?`,
      [id]
    );
    if (currentRows.length === 0) throw new Error('Nhân viên không tồn tại');

    const current = currentRows[0];
    const currentRole = current.AccountRole
      || (current.IsManager ? 'Manager'
        : current.IsCashier ? 'Cashier'
        : current.IsWaiter ? 'Waiter'
        : current.IsKitchen ? 'Kitchen'
        : 'Waiter');

    // ------------------------------------------------
    // Phân cấp quyền: chủ doanh nghiệp > quản lý > nhân viên
    // ------------------------------------------------
    if (currentRole === 'Owner' && actor.role !== 'Owner') {
      throw new Error('Chỉ chủ doanh nghiệp mới được chỉnh sửa hồ sơ chủ doanh nghiệp.');
    }
    if (data.Role === 'Owner' && actor.role !== 'Owner') {
      throw new Error('Chỉ chủ doanh nghiệp mới có thể gán vai trò chủ doanh nghiệp.');
    }
    if (currentRole === 'Manager' && data.Role !== 'Manager' && actor.role !== 'Owner') {
      throw new Error('Chỉ chủ doanh nghiệp mới được đổi vai trò của quản lý.');
    }
    if (currentRole === 'Owner' && data.Role !== 'Owner') {
      throw new Error('Không thể hạ vai trò chủ doanh nghiệp. Hãy tạo tài khoản chủ khác trước nếu cần.');
    }

    const supervisorId = data.SupervisorID ? Number(data.SupervisorID) : null;
    if (supervisorId === Number(id)) throw new Error('Nhân viên không thể là người phụ trách của chính mình');

    await conn.query(
      `UPDATE EMPLOYEE
          SET FullName = ?, Salary = ?, Status = ?, SupervisorID = ?
        WHERE EmployeeID = ?`,
      [data.FullName.trim(), Number(data.Salary), data.Status, supervisorId, id]
    );

    // Điện thoại di động (thuộc tính đa trị EMPLOYEE_PHONE)
    if (data.Phone && data.Phone.trim()) {
      await conn.query(
        `INSERT INTO EMPLOYEE_PHONE (EmployeeID, PhoneType, PhoneNumber, IsPrimary)
         VALUES (?, 'Mobile', ?, 1)
         ON DUPLICATE KEY UPDATE PhoneNumber = VALUES(PhoneNumber), IsPrimary = 1`,
        [id, data.Phone.trim()]
      );
    }

    if (data.Role !== currentRole) {
      // Chuyển vai trò: xoá khỏi subtype cũ, thêm vào subtype mới
      await conn.query('DELETE FROM MANAGER WHERE EmployeeID = ?', [id]);
      await conn.query('DELETE FROM CASHIER WHERE EmployeeID = ?', [id]);
      await conn.query('DELETE FROM WAITER WHERE EmployeeID = ?', [id]);
      await conn.query('DELETE FROM KITCHEN WHERE EmployeeID = ?', [id]);

      if (data.Role === 'Manager') {
        await conn.query(
          `INSERT INTO MANAGER (EmployeeID, BonusRate, Department)
           VALUES (?, ?, ?)`,
          [id, Number(data.BonusRate) || 0, data.Department.trim()]
        );
      } else if (data.Role === 'Cashier') {
        await conn.query(
          `INSERT INTO CASHIER (EmployeeID, CashierCode, Shift)
           VALUES (?, ?, ?)`,
          [id, await nextCashierCode(conn), data.Shift]
        );
      } else if (data.Role === 'Kitchen') {
        await conn.query(
          `INSERT INTO KITCHEN (EmployeeID, KitchenStation, Shift)
           VALUES (?, ?, ?)`,
          [id, data.KitchenStation.trim(), data.KitchenShift || 'Morning']
        );
      } else {
        await conn.query(
          `INSERT INTO WAITER (EmployeeID, ServiceArea, HourlyRate)
           VALUES (?, ?, ?)`,
          [id, data.ServiceArea.trim(), Number(data.HourlyRate)]
        );
      }
    } else if (data.Role === 'Manager') {
      await conn.query(
        `UPDATE MANAGER SET Department = ?, BonusRate = ? WHERE EmployeeID = ?`,
        [data.Department.trim(), Number(data.BonusRate) || 0, id]
      );
    } else if (data.Role === 'Cashier') {
      await conn.query(`UPDATE CASHIER SET Shift = ? WHERE EmployeeID = ?`, [data.Shift, id]);
    } else if (data.Role === 'Waiter') {
      await conn.query(
        `UPDATE WAITER SET ServiceArea = ?, HourlyRate = ? WHERE EmployeeID = ?`,
        [data.ServiceArea.trim(), Number(data.HourlyRate), id]
      );
    } else if (data.Role === 'Kitchen') {
      await conn.query(
        `UPDATE KITCHEN SET KitchenStation = ?, Shift = ? WHERE EmployeeID = ?`,
        [data.KitchenStation.trim(), data.KitchenShift || 'Morning', id]
      );
    }

    // Tài khoản: đồng bộ vai trò + trạng thái hoạt động
    await conn.query(
      `UPDATE USER_ACCOUNT
          SET Role = ?, IsActive = ?
        WHERE EmployeeID = ?`,
      [data.Role, data.Status === 'Active' ? 1 : 0, id]
    );

    await conn.commit();
    return true;
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

// ============================================================
// Tạo tài khoản nhân viên mới (Manager cấp tài khoản + mật khẩu)
// ============================================================
async function createEmployee(data) {
  const errors = validate(data);

  const username = (data.Username || '').trim().toLowerCase();
  if (!/^[a-z0-9._-]{3,50}$/.test(username)) {
    errors.push('Tên đăng nhập gồm 3–50 ký tự chữ, số, dấu chấm, gạch dưới hoặc gạch ngang');
  }
  if (!data.Password || String(data.Password).length < 6) {
    errors.push('Mật khẩu phải từ 6 ký tự');
  }
  if (String(data.Password || '') !== String(data.ConfirmPassword || '')) {
    errors.push('Mật khẩu nhập lại không khớp');
  }
  if (errors.length) {
    const err = new Error(errors.join('; '));
    err.validation = errors;
    throw err;
  }

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    const [dup] = await conn.query(
      'SELECT AccountID FROM USER_ACCOUNT WHERE Username = ?',
      [username]
    );
    if (dup.length) throw new Error('Tên đăng nhập đã tồn tại');

    const [[codeRow]] = await conn.query(
      `SELECT COALESCE(MAX(CAST(SUBSTRING(EmployeeCode, 4) AS UNSIGNED)), 0) + 1 AS NextNo
         FROM EMPLOYEE WHERE EmployeeCode LIKE 'EMP%'`
    );
    const employeeCode = 'EMP' + String(codeRow.NextNo).padStart(3, '0');

    const [empResult] = await conn.query(
      `INSERT INTO EMPLOYEE (EmployeeCode, FullName, Gender, DateOfBirth, Salary, HireDate, Status, SupervisorID)
       VALUES (?, ?, ?, ?, ?, CURDATE(), 'Active', ?)`,
      [
        employeeCode,
        data.FullName.trim(),
        ['Male', 'Female', 'Other'].includes(data.Gender) ? data.Gender : 'Other',
        data.DateOfBirth || null,
        Number(data.Salary),
        data.SupervisorID ? Number(data.SupervisorID) : null,
      ]
    );
    const employeeId = empResult.insertId;

    if (data.Phone && data.Phone.trim()) {
      await conn.query(
        `INSERT INTO EMPLOYEE_PHONE (EmployeeID, PhoneType, PhoneNumber, IsPrimary)
         VALUES (?, 'Mobile', ?, 1)`,
        [employeeId, data.Phone.trim()]
      );
    }

    if (data.Role === 'Manager') {
      await conn.query(
        `INSERT INTO MANAGER (EmployeeID, BonusRate, Department) VALUES (?, ?, ?)`,
        [employeeId, Number(data.BonusRate) || 0, data.Department.trim()]
      );
    } else if (data.Role === 'Cashier') {
      await conn.query(
        `INSERT INTO CASHIER (EmployeeID, CashierCode, Shift) VALUES (?, ?, ?)`,
        [employeeId, await nextCashierCode(conn), data.Shift]
      );
    } else if (data.Role === 'Kitchen') {
      await conn.query(
        `INSERT INTO KITCHEN (EmployeeID, KitchenStation, Shift) VALUES (?, ?, ?)`,
        [employeeId, data.KitchenStation.trim(), data.KitchenShift || 'Morning']
      );
    } else {
      await conn.query(
        `INSERT INTO WAITER (EmployeeID, ServiceArea, HourlyRate) VALUES (?, ?, ?)`,
        [employeeId, data.ServiceArea.trim(), Number(data.HourlyRate)]
      );
    }

    await conn.query(
      `INSERT INTO USER_ACCOUNT (EmployeeID, Username, PasswordHash, Role, IsActive)
       VALUES (?, ?, ?, ?, 1)`,
      [employeeId, username, hashPassword(data.Password), data.Role]
    );

    await conn.commit();
    return { employeeId, employeeCode, username };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

// ============================================================
// Thu hồi tài khoản khi nhân viên nghỉ việc.
// Không xoá dữ liệu lịch sử: khoá đăng nhập + ghi lý do nghỉ.
// ============================================================
async function terminateEmployee(id, { category, detail, managerId, actorRole }) {
  const errors = [];
  if (!TERMINATION_REASONS.includes(category)) errors.push('Vui lòng chọn lý do nghỉ việc');
  if (!detail || detail.trim().length < 5) errors.push('Vui lòng ghi rõ lý do (ít nhất 5 ký tự)');
  if (Number(id) === Number(managerId)) errors.push('Bạn không thể tự thu hồi tài khoản của chính mình');
  if (errors.length) {
    const err = new Error(errors.join('; '));
    err.validation = errors;
    throw err;
  }

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    const [rows] = await conn.query(
      `SELECT e.EmployeeID, e.FullName, e.Status, u.Role, u.IsActive
         FROM EMPLOYEE e LEFT JOIN USER_ACCOUNT u ON u.EmployeeID = e.EmployeeID
        WHERE e.EmployeeID = ? FOR UPDATE`,
      [id]
    );
    if (!rows.length) throw new Error('Nhân viên không tồn tại');
    const emp = rows[0];
    if (emp.Status === 'Inactive') throw new Error('Tài khoản nhân viên này đã được thu hồi trước đó');

    if (emp.Role === 'Owner') {
      throw new Error('Không thể thu hồi tài khoản chủ doanh nghiệp.');
    }
    if (emp.Role === 'Manager' && actorRole !== 'Owner') {
      throw new Error('Chỉ chủ doanh nghiệp mới được thu hồi (sa thải) tài khoản quản lý.');
    }

    if (emp.Role === 'Manager') {
      const [[count]] = await conn.query(
        `SELECT COUNT(*) AS ActiveManagers
           FROM USER_ACCOUNT u JOIN EMPLOYEE e ON e.EmployeeID = u.EmployeeID
          WHERE u.Role = 'Manager' AND u.IsActive = 1 AND e.Status = 'Active'`
      );
      if (Number(count.ActiveManagers) <= 1) {
        throw new Error('Phải còn ít nhất một quản lý đang hoạt động');
      }
    }

    await conn.query(`UPDATE EMPLOYEE SET Status = 'Inactive' WHERE EmployeeID = ?`, [id]);
    await conn.query('UPDATE USER_ACCOUNT SET IsActive = 0 WHERE EmployeeID = ?', [id]);
    await conn.query(
      `INSERT INTO ACCOUNT_TERMINATION (EmployeeID, ReasonCategory, ReasonDetail, TerminatedBy)
       VALUES (?, ?, ?, ?)`,
      [id, category, detail.trim(), managerId || null]
    );

    await conn.commit();
    return { name: emp.FullName };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

// ============================================================
// Xoá dữ liệu tài khoản của nhân viên đã nghỉ (chỉ khi đã thu hồi).
// Xoá tài khoản đăng nhập + lịch làm + chấm công + hồ sơ phụ.
// Nếu nhân viên còn dữ liệu nghiệp vụ bắt buộc giữ (hoá đơn, phiếu nhập),
// hồ sơ EMPLOYEE được giữ lại nhưng tài khoản đăng nhập đã bị xoá.
// ============================================================
async function purgeEmployee(id, actor = {}) {
  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    const [rows] = await conn.query(
      `SELECT e.EmployeeID, e.FullName, e.Status, u.Role
         FROM EMPLOYEE e LEFT JOIN USER_ACCOUNT u ON u.EmployeeID = e.EmployeeID
        WHERE e.EmployeeID = ? FOR UPDATE`,
      [id]
    );
    if (!rows.length) throw new Error('Nhân viên không tồn tại');
    const emp = rows[0];

    if (emp.Role === 'Owner') throw new Error('Không thể xoá dữ liệu của chủ doanh nghiệp.');
    if (emp.Role === 'Manager' && actor.role !== 'Owner') {
      throw new Error('Chỉ chủ doanh nghiệp mới được xoá dữ liệu tài khoản quản lý.');
    }
    if (emp.Status !== 'Inactive') {
      throw new Error('Chỉ xoá được tài khoản đã thu hồi. Hãy thu hồi tài khoản trước.');
    }

    await conn.query('DELETE FROM ATTENDANCE WHERE EmployeeID = ?', [id]);
    await conn.query('DELETE FROM WORK_SHIFT WHERE EmployeeID = ?', [id]);
    await conn.query('DELETE FROM WORKS_IN WHERE EmployeeID = ?', [id]);
    await conn.query('DELETE FROM ACCOUNT_TERMINATION WHERE EmployeeID = ?', [id]);
    await conn.query('DELETE FROM EMPLOYEE_PHONE WHERE EmployeeID = ?', [id]);
    await conn.query('DELETE FROM USER_ACCOUNT WHERE EmployeeID = ?', [id]);
    await conn.query('DELETE FROM MANAGER WHERE EmployeeID = ?', [id]);
    await conn.query('DELETE FROM CASHIER WHERE EmployeeID = ?', [id]);
    await conn.query('DELETE FROM WAITER WHERE EmployeeID = ?', [id]);
    await conn.query('DELETE FROM KITCHEN WHERE EmployeeID = ?', [id]);

    let profileDeleted = false;
    try {
      await conn.query('DELETE FROM EMPLOYEE WHERE EmployeeID = ?', [id]);
      profileDeleted = true;
    } catch (fkErr) {
      // Còn hoá đơn / phiếu nhập tham chiếu -> giữ hồ sơ, chỉ xoá tài khoản
      if (fkErr.code !== 'ER_ROW_IS_REFERENCED_2' && fkErr.errno !== 1451) throw fkErr;
    }

    await conn.commit();
    return { name: emp.FullName, profileDeleted };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

async function getTerminations(employeeId) {
  const [rows] = await db.query(
    `SELECT at.*, m.FullName AS TerminatedByName
       FROM ACCOUNT_TERMINATION at
       LEFT JOIN EMPLOYEE m ON m.EmployeeID = at.TerminatedBy
      WHERE at.EmployeeID = ?
      ORDER BY at.TerminatedAt DESC`,
    [employeeId]
  );
  return rows;
}

module.exports = {
  getAll,
  getById,
  update,
  createEmployee,
  terminateEmployee,
  purgeEmployee,
  getTerminations,
  getSupervisorOptions,
  validate,
  hashPassword,
  ROLES,
  EMP_STATUSES,
  SHIFTS,
  TERMINATION_REASONS,
};
