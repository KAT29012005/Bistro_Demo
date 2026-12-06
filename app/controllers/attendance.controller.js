// ============================================================
// controllers/attendance.controller.js
// Nhân viên: xem lịch, đăng ký ca, chấm công vào/ra
// Quản lý : xem bảng chấm công toàn bộ nhân sự
// ============================================================
const attendanceModel = require('../models/attendance.model');
const staffModel = require('../models/staff.model');

function nowParts() {
  const now = new Date();
  return {
    today: now.toLocaleDateString('vi-VN', { weekday: 'long', day: '2-digit', month: '2-digit', year: 'numeric' }),
    time: now.toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit' }),
    dateInput: `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`,
  };
}

async function index(req, res) {
  try {
    const { month, year } = attendanceModel.normalizeMonth(req.query.month, req.query.year);
    const employeeId = req.session.user.employeeId;

    const [schedule, todayShifts, todayAttendance, summary] = await Promise.all([
      attendanceModel.getMonthSchedule(employeeId, month, year),
      attendanceModel.getTodayShifts(employeeId),
      attendanceModel.getTodayAttendance(employeeId),
      attendanceModel.getEmployeeSummary(employeeId, month, year),
    ]);

    const upcoming = schedule.filter(s => s.DisplayStatus === 'Upcoming').slice(0, 8);
    const clock = nowParts();

    return res.render('attendance/index', {
      title: 'Chấm công & lịch làm',
      user: req.session.user,
      schedule,
      upcoming,
      todayShifts,
      todayAttendance,
      summary,
      month,
      year,
      clock,
      shifts: attendanceModel.SHIFTS,
      errors: null,
    });
  } catch (err) {
    console.error('Attendance index error:', err);
    return res.status(500).render('errors/500', {
      title: 'Lỗi chấm công',
      user: req.session.user,
      error: { message: err.message },
    });
  }
}

async function checkIn(req, res) {
  try {
    const result = await attendanceModel.checkIn(req.session.user.employeeId);
    req.flash('success', result.status === 'Late'
      ? 'Đã chấm công vào — ghi nhận đi muộn: ' + (result.note || '')
      : 'Đã chấm công vào. Chúc bạn một ca làm việc hiệu quả!');
  } catch (err) {
    req.flash('danger', err.message);
  }
  return res.redirect('/attendance');
}

async function checkOut(req, res) {
  try {
    await attendanceModel.checkOut(req.session.user.employeeId);
    req.flash('success', 'Đã chấm công ra. Hẹn gặp lại ca sau!');
  } catch (err) {
    req.flash('danger', err.message);
  }
  return res.redirect('/attendance');
}

async function register(req, res) {
  try {
    const result = await attendanceModel.registerSchedule(req.session.user.employeeId, {
      mode: ['day', 'week', 'month'].includes(req.body.mode) ? req.body.mode : 'week',
      startDate: req.body.startDate,
      shifts: req.body.shifts,
      note: req.body.note,
    });
    req.flash('success', `Đã đăng ký ${result.inserted} ca trong ${result.days} ngày` +
      (result.skipped ? ` (bỏ qua ${result.skipped} ca đã có).` : '.'));
  } catch (err) {
    req.flash('danger', 'Không đăng ký được lịch: ' + err.message);
  }
  return res.redirect('/attendance');
}

async function remove(req, res) {
  try {
    await attendanceModel.removeShift(req.session.user.employeeId, Number(req.params.id));
    req.flash('success', 'Đã huỷ ca làm đã chọn.');
  } catch (err) {
    req.flash('danger', 'Không huỷ được ca: ' + err.message);
  }
  return res.redirect('/attendance');
}

// GET /staff/attendance — chỉ Manager
async function team(req, res) {
  try {
    const { month, year } = attendanceModel.normalizeMonth(req.query.month, req.query.year);
    const employeeId = req.query.employee ? Number(req.query.employee) : null;

    const [teamSummary, daily, staff] = await Promise.all([
      attendanceModel.getTeamSummary(month, year),
      attendanceModel.getDailyReport(month, year, employeeId),
      staffModel.getAll(),
    ]);

    const totals = teamSummary.reduce((acc, s) => ({
      scheduled: acc.scheduled + s.scheduledDays,
      attended: acc.attended + s.attendedDays,
      absent: acc.absent + s.absentDays,
      late: acc.late + s.lateDays,
      hours: acc.hours + s.workedHours,
    }), { scheduled: 0, attended: 0, absent: 0, late: 0, hours: 0 });

    return res.render('attendance/team', {
      title: 'Bảng chấm công nhân sự',
      user: req.session.user,
      teamSummary,
      daily: daily.slice(0, 300),
      dailyTotal: daily.length,
      staff,
      month,
      year,
      employeeId,
      totals,
      clock: nowParts(),
    });
  } catch (err) {
    console.error('Team attendance error:', err);
    return res.status(500).render('errors/500', {
      title: 'Lỗi bảng chấm công',
      user: req.session.user,
      error: { message: err.message },
    });
  }
}

module.exports = { index, checkIn, checkOut, register, remove, team };
