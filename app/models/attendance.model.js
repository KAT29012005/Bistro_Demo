// ============================================================
// models/attendance.model.js
// Lịch làm việc (WORK_SHIFT) + chấm công (ATTENDANCE)
//   - Nhân viên đăng ký lịch theo tuần hoặc theo tháng
//   - Nhân viên tự chấm công vào/ra
//   - Quản lý xem tổng hợp: số ca, ngày đi làm, vắng, đi muộn, giờ làm
// ============================================================
const db = require('../config/db.config');

const SHIFTS = {
  Morning: { label: 'Ca sáng', start: '06:00', end: '12:00' },
  Afternoon: { label: 'Ca chiều', start: '12:00', end: '18:00' },
  Evening: { label: 'Ca tối', start: '18:00', end: '23:00' },
  Office: { label: 'Hành chính', start: '08:00', end: '17:00' },
};

const LATE_MINUTES = 15;          // sau 15 phút tính là đi muộn
const ABSENT_AFTER_MINUTES = 60;  // muộn quá 60 phút tính là vắng
const MAX_REGISTER_DAYS = 62;

function normalizeMonth(month, year) {
  const now = new Date();
  const m = Number(month);
  const y = Number(year);
  return {
    month: m >= 1 && m <= 12 ? m : now.getMonth() + 1,
    year: y >= 2000 && y <= 2100 ? y : now.getFullYear(),
  };
}

function ymd(date) {
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
}

function shiftLabel(startTime, endTime) {
  const start = String(startTime).slice(0, 5);
  const end = String(endTime).slice(0, 5);
  const found = Object.values(SHIFTS).find(s => s.start === start && s.end === end);
  return found ? found.label : `${start} – ${end}`;
}

// Lịch của 1 nhân viên trong tháng, kèm trạng thái chấm công
async function getMonthSchedule(employeeId, month, year) {
  const { month: m, year: y } = normalizeMonth(month, year);
  const [rows] = await db.query(
    `SELECT ws.ShiftID, ws.ShiftDate, ws.StartTime, ws.EndTime, ws.Note,
            a.AttendanceID, a.CheckIn, a.CheckOut, a.Status AS AttendanceStatus,
            a.Note AS AttendanceNote
       FROM WORK_SHIFT ws
       LEFT JOIN ATTENDANCE a
         ON a.EmployeeID = ws.EmployeeID AND a.WorkDate = ws.ShiftDate
      WHERE ws.EmployeeID = ?
        AND MONTH(ws.ShiftDate) = ? AND YEAR(ws.ShiftDate) = ?
      ORDER BY ws.ShiftDate, ws.StartTime`,
    [employeeId, m, y]
  );

  const today = ymd(new Date());
  return rows.map(row => {
    const date = ymd(new Date(row.ShiftDate));
    let status = row.AttendanceStatus;
    if (!status) status = date < today ? 'Absent' : 'Upcoming';
    return {
      ...row,
      DateKey: date,
      ShiftLabel: shiftLabel(row.StartTime, row.EndTime),
      DisplayStatus: status,
    };
  });
}

// Ca hôm nay của nhân viên
async function getTodayShifts(employeeId) {
  const [rows] = await db.query(
    `SELECT ShiftID, ShiftDate, StartTime, EndTime, Note
       FROM WORK_SHIFT
      WHERE EmployeeID = ? AND ShiftDate = CURDATE()
      ORDER BY StartTime`,
    [employeeId]
  );
  return rows.map(r => ({ ...r, ShiftLabel: shiftLabel(r.StartTime, r.EndTime) }));
}

async function getTodayAttendance(employeeId) {
  const [rows] = await db.query(
    `SELECT AttendanceID, WorkDate, CheckIn, CheckOut, Status, Note
       FROM ATTENDANCE WHERE EmployeeID = ? AND WorkDate = CURDATE()`,
    [employeeId]
  );
  return rows[0] || null;
}

// Chấm công vào
async function checkIn(employeeId) {
  const existing = await getTodayAttendance(employeeId);
  if (existing && existing.CheckIn) throw new Error('Hôm nay bạn đã chấm công vào rồi');

  const shifts = await getTodayShifts(employeeId);
  let status = 'Present';
  let note = shifts.length ? null : 'Chấm công ngoài lịch đã đăng ký';

  if (shifts.length) {
    const start = new Date(`${ymd(new Date())}T${String(shifts[0].StartTime).slice(0, 5)}:00`);
    const lateMs = Date.now() - (start.getTime() + LATE_MINUTES * 60000);
    if (lateMs > 0) {
      const lateMinutes = Math.round(lateMs / 60000) + LATE_MINUTES;
      if (lateMinutes > ABSENT_AFTER_MINUTES) {
        // Muộn quá 1 giờ: tính là vắng ca, không chỉ "đi muộn"
        status = 'Absent';
        note = `Vào muộn ${lateMinutes} phút — quá ${ABSENT_AFTER_MINUTES} phút nên tính vắng ca`;
      } else {
        status = 'Late';
        note = `Vào muộn ${lateMinutes} phút`;
      }
    }
  }

  if (existing) {
    await db.query(
      `UPDATE ATTENDANCE SET CheckIn = NOW(), Status = ?, Note = ? WHERE AttendanceID = ?`,
      [status, note, existing.AttendanceID]
    );
    return { status, note };
  }

  await db.query(
    `INSERT INTO ATTENDANCE (EmployeeID, WorkDate, CheckIn, Status, Note)
     VALUES (?, CURDATE(), NOW(), ?, ?)`,
    [employeeId, status, note]
  );
  return { status, note };
}

// Chấm công ra
async function checkOut(employeeId) {
  const existing = await getTodayAttendance(employeeId);
  if (!existing || !existing.CheckIn) throw new Error('Bạn chưa chấm công vào hôm nay');
  if (existing.CheckOut) throw new Error('Hôm nay bạn đã chấm công ra rồi');

  await db.query(
    `UPDATE ATTENDANCE SET CheckOut = NOW() WHERE AttendanceID = ?`,
    [existing.AttendanceID]
  );
  return true;
}

// Đăng ký lịch: 1 tuần (7 ngày) hoặc cả tháng, nhiều ca
async function registerSchedule(employeeId, { mode, startDate, shifts, note }) {
  const validShifts = (Array.isArray(shifts) ? shifts : [shifts]).filter(s => SHIFTS[s]);
  if (validShifts.length === 0) throw new Error('Chọn ít nhất một ca làm việc');
  if (!startDate || isNaN(new Date(startDate).getTime())) throw new Error('Ngày bắt đầu không hợp lệ');

  const start = new Date(startDate + 'T00:00:00');
  const today = new Date();
  today.setHours(0, 0, 0, 0);
  if (start < today) throw new Error('Không thể đăng ký lịch cho ngày đã qua');

  let dates = [];
  if (mode === 'day') {
    dates = [new Date(start)];
  } else if (mode === 'month') {
    const y = start.getFullYear();
    const m = start.getMonth();
    const days = new Date(y, m + 1, 0).getDate();
    for (let d = 1; d <= days; d++) dates.push(new Date(y, m, d));
  } else {
    for (let d = 0; d < 7; d++) {
      const day = new Date(start);
      day.setDate(start.getDate() + d);
      dates.push(day);
    }
  }
  dates = dates.filter(d => d >= today);
  if (dates.length === 0) throw new Error('Không có ngày hợp lệ để đăng ký');
  if (dates.length > MAX_REGISTER_DAYS) dates = dates.slice(0, MAX_REGISTER_DAYS);

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();
    let inserted = 0;
    let skipped = 0;

    for (const date of dates) {
      const dateKey = ymd(date);
      for (const shiftKey of validShifts) {
        const shift = SHIFTS[shiftKey];
        const [dup] = await conn.query(
          `SELECT ShiftID FROM WORK_SHIFT
            WHERE EmployeeID = ? AND ShiftDate = ? AND StartTime = ?`,
          [employeeId, dateKey, `${shift.start}:00`]
        );
        if (dup.length) { skipped += 1; continue; }
        await conn.query(
          `INSERT INTO WORK_SHIFT (EmployeeID, ShiftDate, StartTime, EndTime, Note)
           VALUES (?, ?, ?, ?, ?)`,
          [employeeId, dateKey, `${shift.start}:00`, `${shift.end}:00`, (note || 'Đăng ký lịch làm việc').slice(0, 255)]
        );
        inserted += 1;
      }
    }

    await conn.commit();
    return { inserted, skipped, days: dates.length };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

// Hủy một ca đã đăng ký (chỉ ca từ hôm nay trở đi)
async function removeShift(employeeId, shiftId) {
  const [rows] = await db.query(
    `SELECT ShiftID, ShiftDate FROM WORK_SHIFT WHERE ShiftID = ? AND EmployeeID = ?`,
    [shiftId, employeeId]
  );
  if (!rows.length) throw new Error('Không tìm thấy ca làm');
  if (ymd(new Date(rows[0].ShiftDate)) < ymd(new Date())) {
    throw new Error('Chỉ có thể huỷ ca từ hôm nay trở đi');
  }
  await db.query('DELETE FROM WORK_SHIFT WHERE ShiftID = ? AND EmployeeID = ?', [shiftId, employeeId]);
  return true;
}

// Tổng hợp của 1 nhân viên trong tháng
async function getEmployeeSummary(employeeId, month, year) {
  const { month: m, year: y } = normalizeMonth(month, year);

  const [[scheduled]] = await db.query(
    `SELECT COUNT(*) AS TotalShifts,
            COUNT(DISTINCT ShiftDate) AS ScheduledDays,
            COALESCE(SUM(TIMESTAMPDIFF(MINUTE, StartTime, EndTime)), 0) AS ScheduledMinutes
       FROM WORK_SHIFT
      WHERE EmployeeID = ? AND MONTH(ShiftDate) = ? AND YEAR(ShiftDate) = ?`,
    [employeeId, m, y]
  );

  const [[att]] = await db.query(
    `SELECT COUNT(*) AS AttendedDays,
            SUM(CASE WHEN Status = 'Late' THEN 1 ELSE 0 END) AS LateDays,
            SUM(CASE WHEN Status = 'Leave' THEN 1 ELSE 0 END) AS LeaveDays,
            COALESCE(SUM(CASE WHEN CheckIn IS NOT NULL AND CheckOut IS NOT NULL
                              THEN TIMESTAMPDIFF(MINUTE, CheckIn, CheckOut) ELSE 0 END), 0) AS WorkedMinutes
       FROM ATTENDANCE
      WHERE EmployeeID = ? AND MONTH(WorkDate) = ? AND YEAR(WorkDate) = ?`,
    [employeeId, m, y]
  );

  // Ngày đã lên lịch nhưng đã qua mà không chấm công
  const [[absent]] = await db.query(
    `SELECT COUNT(DISTINCT ws.ShiftDate) AS AbsentDays
       FROM WORK_SHIFT ws
       LEFT JOIN ATTENDANCE a ON a.EmployeeID = ws.EmployeeID AND a.WorkDate = ws.ShiftDate
      WHERE ws.EmployeeID = ?
        AND MONTH(ws.ShiftDate) = ? AND YEAR(ws.ShiftDate) = ?
        AND ws.ShiftDate < CURDATE()
        AND a.AttendanceID IS NULL`,
    [employeeId, m, y]
  );

  return {
    scheduledDays: Number(scheduled.ScheduledDays) || 0,
    totalShifts: Number(scheduled.TotalShifts) || 0,
    scheduledHours: Math.round((Number(scheduled.ScheduledMinutes) || 0) / 60 * 10) / 10,
    attendedDays: Number(att.AttendedDays) || 0,
    lateDays: Number(att.LateDays) || 0,
    leaveDays: Number(att.LeaveDays) || 0,
    workedHours: Math.round((Number(att.WorkedMinutes) || 0) / 60 * 10) / 10,
    absentDays: Number(absent.AbsentDays) || 0,
  };
}

// Tổng hợp toàn bộ nhân viên cho Manager
async function getTeamSummary(month, year) {
  const { month: m, year: y } = normalizeMonth(month, year);
  const [employees] = await db.query(
    `SELECT e.EmployeeID, e.EmployeeCode, e.FullName, e.Status,
            COALESCE(u.Role,
              CASE WHEN mg.EmployeeID IS NOT NULL THEN 'Manager'
                   WHEN ca.EmployeeID IS NOT NULL THEN 'Cashier'
                   WHEN wa.EmployeeID IS NOT NULL THEN 'Waiter'
                   WHEN ki.EmployeeID IS NOT NULL THEN 'Kitchen'
                   ELSE 'Staff' END) AS Role
       FROM EMPLOYEE e
       LEFT JOIN USER_ACCOUNT u ON u.EmployeeID = e.EmployeeID
       LEFT JOIN MANAGER mg ON mg.EmployeeID = e.EmployeeID
       LEFT JOIN CASHIER ca ON ca.EmployeeID = e.EmployeeID
       LEFT JOIN WAITER wa ON wa.EmployeeID = e.EmployeeID
       LEFT JOIN KITCHEN ki ON ki.EmployeeID = e.EmployeeID
      WHERE e.Status <> 'Inactive'
      ORDER BY FIELD(u.Role,'Manager','Cashier','Waiter','Kitchen','Admin'), e.FullName`
  );

  const [schedules] = await db.query(
    `SELECT EmployeeID,
            COUNT(*) AS TotalShifts,
            COUNT(DISTINCT ShiftDate) AS ScheduledDays,
            COALESCE(SUM(TIMESTAMPDIFF(MINUTE, StartTime, EndTime)), 0) AS ScheduledMinutes
       FROM WORK_SHIFT
      WHERE MONTH(ShiftDate) = ? AND YEAR(ShiftDate) = ?
      GROUP BY EmployeeID`,
    [m, y]
  );

  const [attendance] = await db.query(
    `SELECT EmployeeID,
            COUNT(*) AS AttendedDays,
            SUM(CASE WHEN Status = 'Late' THEN 1 ELSE 0 END) AS LateDays,
            SUM(CASE WHEN Status = 'Leave' THEN 1 ELSE 0 END) AS LeaveDays,
            COALESCE(SUM(CASE WHEN CheckIn IS NOT NULL AND CheckOut IS NOT NULL
                              THEN TIMESTAMPDIFF(MINUTE, CheckIn, CheckOut) ELSE 0 END), 0) AS WorkedMinutes
       FROM ATTENDANCE
      WHERE MONTH(WorkDate) = ? AND YEAR(WorkDate) = ?
      GROUP BY EmployeeID`,
    [m, y]
  );

  const [absences] = await db.query(
    `SELECT ws.EmployeeID, COUNT(DISTINCT ws.ShiftDate) AS AbsentDays
       FROM WORK_SHIFT ws
       LEFT JOIN ATTENDANCE a ON a.EmployeeID = ws.EmployeeID AND a.WorkDate = ws.ShiftDate
      WHERE MONTH(ws.ShiftDate) = ? AND YEAR(ws.ShiftDate) = ?
        AND ws.ShiftDate < CURDATE() AND a.AttendanceID IS NULL
      GROUP BY ws.EmployeeID`,
    [m, y]
  );

  const byEmp = new Map(employees.map(e => [String(e.EmployeeID), {
    ...e,
    RoleLabel: { Manager: 'Quản lý', Cashier: 'Thu ngân', Waiter: 'Phục vụ', Kitchen: 'Bếp', Admin: 'Quản trị' }[e.Role] || e.Role,
    scheduledDays: 0, totalShifts: 0, scheduledHours: 0,
    attendedDays: 0, lateDays: 0, leaveDays: 0, workedHours: 0, absentDays: 0,
  }]));

  for (const row of schedules) {
    const emp = byEmp.get(String(row.EmployeeID));
    if (!emp) continue;
    emp.scheduledDays = Number(row.ScheduledDays) || 0;
    emp.totalShifts = Number(row.TotalShifts) || 0;
    emp.scheduledHours = Math.round((Number(row.ScheduledMinutes) || 0) / 60 * 10) / 10;
  }
  for (const row of attendance) {
    const emp = byEmp.get(String(row.EmployeeID));
    if (!emp) continue;
    emp.attendedDays = Number(row.AttendedDays) || 0;
    emp.lateDays = Number(row.LateDays) || 0;
    emp.leaveDays = Number(row.LeaveDays) || 0;
    emp.workedHours = Math.round((Number(row.WorkedMinutes) || 0) / 60 * 10) / 10;
  }
  for (const row of absences) {
    const emp = byEmp.get(String(row.EmployeeID));
    if (emp) emp.absentDays = Number(row.AbsentDays) || 0;
  }

  return [...byEmp.values()];
}

// Bảng chấm công chi tiết theo ngày (Manager)
async function getDailyReport(month, year, employeeId) {
  const { month: m, year: y } = normalizeMonth(month, year);
  const params = [m, y];
  let empFilter = '';
  if (employeeId) {
    empFilter = 'AND ws.EmployeeID = ?';
    params.push(employeeId);
  }

  const [rows] = await db.query(
    `SELECT ws.ShiftID, ws.EmployeeID, ws.ShiftDate, ws.StartTime, ws.EndTime, ws.Note,
            e.EmployeeCode, e.FullName,
            COALESCE(u.Role, 'Staff') AS Role,
            a.AttendanceID, a.CheckIn, a.CheckOut, a.Status AS AttendanceStatus, a.Note AS AttendanceNote,
            CASE WHEN a.CheckIn IS NOT NULL AND a.CheckOut IS NOT NULL
                 THEN ROUND(TIMESTAMPDIFF(MINUTE, a.CheckIn, a.CheckOut) / 60, 1) END AS HoursWorked
       FROM WORK_SHIFT ws
       JOIN EMPLOYEE e ON e.EmployeeID = ws.EmployeeID
       LEFT JOIN USER_ACCOUNT u ON u.EmployeeID = e.EmployeeID
       LEFT JOIN ATTENDANCE a ON a.EmployeeID = ws.EmployeeID AND a.WorkDate = ws.ShiftDate
      WHERE MONTH(ws.ShiftDate) = ? AND YEAR(ws.ShiftDate) = ? ${empFilter}
      ORDER BY ws.ShiftDate DESC, ws.StartTime, e.FullName`,
    params
  );

  const today = ymd(new Date());
  return rows.map(row => {
    const date = ymd(new Date(row.ShiftDate));
    let status = row.AttendanceStatus;
    if (!status) status = date < today ? 'Absent' : 'Upcoming';
    return {
      ...row,
      DateKey: date,
      ShiftLabel: shiftLabel(row.StartTime, row.EndTime),
      DisplayStatus: status,
      RoleLabel: { Manager: 'Quản lý', Cashier: 'Thu ngân', Waiter: 'Phục vụ', Kitchen: 'Bếp', Admin: 'Quản trị' }[row.Role] || row.Role,
    };
  });
}

module.exports = {
  SHIFTS,
  normalizeMonth,
  getMonthSchedule,
  getTodayShifts,
  getTodayAttendance,
  checkIn,
  checkOut,
  registerSchedule,
  removeShift,
  getEmployeeSummary,
  getTeamSummary,
  getDailyReport,
};
