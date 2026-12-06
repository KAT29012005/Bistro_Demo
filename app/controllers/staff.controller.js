// ============================================================
// controllers/staff.controller.js
// Quản lý nhân sự — chỉ vai trò Manager được phép (chặn ở route + tại đây)
// ============================================================
const staffModel = require('../models/staff.model');

async function index(req, res) {
  try {
    const staff = await staffModel.getAll();
    const summary = {
      total: staff.length,
      Manager: staff.filter(s => s.Role === 'Manager').length,
      Cashier: staff.filter(s => s.Role === 'Cashier').length,
      Waiter: staff.filter(s => s.Role === 'Waiter').length,
      Kitchen: staff.filter(s => s.Role === 'Kitchen').length,
      active: staff.filter(s => s.Status === 'Active').length,
      inactive: staff.filter(s => s.Status !== 'Active').length,
    };

    res.render('staff/list', {
      title: 'Danh sách nhân sự',
      user: req.session.user,
      staff,
      summary,
      isOwner: req.session.user.role === 'Owner',
      currentEmployeeId: req.session.user.employeeId,
      filters: { role: req.query.role || '', status: req.query.status || '' },
      terminationReasons: staffModel.TERMINATION_REASONS,
    });
  } catch (err) {
    console.error('Staff index error:', err);
    res.status(500).render('errors/500', {
      title: 'Lỗi', user: req.session.user, error: { message: err.message },
    });
  }
}

async function showEditForm(req, res) {
  try {
    const id = parseInt(req.params.id);
    const member = await staffModel.getById(id);
    if (!member) {
      return res.status(404).render('errors/404', {
        title: 'Không tìm thấy', user: req.session.user, url: req.url,
      });
    }
    const supervisors = await staffModel.getSupervisorOptions(id);

    res.render('staff/form', {
      title: 'Chỉnh sửa nhân sự',
      user: req.session.user,
      member,
      supervisors,
      errors: null,
      isSelf: id === req.session.user.employeeId,
      options: {
        // Chủ doanh nghiệp dùng chung hồ sơ MANAGER nên cần hiện đúng vai trò khi sửa
        roles: member.Role === 'Owner' ? [...staffModel.ROLES, 'Owner'] : staffModel.ROLES,
        statuses: staffModel.EMP_STATUSES,
        shifts: staffModel.SHIFTS,
      },
    });
  } catch (err) {
    console.error('Staff edit form error:', err);
    res.status(500).render('errors/500', {
      title: 'Lỗi', user: req.session.user, error: { message: err.message },
    });
  }
}

async function update(req, res) {
  const id = parseInt(req.params.id);
  const data = {
    FullName: (req.body.FullName || '').trim(),
    Salary: req.body.Salary,
    Status: req.body.Status,
    Role: req.body.Role,
    SupervisorID: req.body.SupervisorID || null,
    Phone: (req.body.Phone || '').trim(),
    Shift: req.body.Shift,
    ServiceArea: (req.body.ServiceArea || '').trim(),
    HourlyRate: req.body.HourlyRate,
    Department: (req.body.Department || '').trim(),
    BonusRate: req.body.BonusRate,
    KitchenStation: (req.body.KitchenStation || '').trim(),
    KitchenShift: req.body.KitchenShift,
  };

  try {
    const member = await staffModel.getById(id);
    if (!member) {
      return res.status(404).render('errors/404', {
        title: 'Không tìm thấy', user: req.session.user, url: req.url,
      });
    }

    // Không cho tự hạ vai trò hoặc tự vô hiệu hoá tài khoản đang dùng
    const isSelf = id === req.session.user.employeeId;
    if (isSelf && data.Role !== member.Role) {
      return renderForm(req, res, member, 'Bạn không thể tự thay đổi vai trò của chính mình.', 400);
    }
    if (isSelf && data.Status !== 'Active') {
      return renderForm(req, res, member, 'Bạn không thể tự vô hiệu hoá tài khoản đang đăng nhập.', 400);
    }

    // Không để hệ thống mất Manager cuối cùng
    if (member.Role === 'Manager' && data.Role !== 'Manager') {
      const all = await staffModel.getAll();
      const managers = all.filter(s => s.Role === 'Manager' && s.Status === 'Active');
      if (managers.length <= 1) {
        return renderForm(req, res, member, 'Phải còn ít nhất một quản lý đang hoạt động.', 400);
      }
    }

    await staffModel.update(id, data, {
      role: req.session.user.role,
      employeeId: req.session.user.employeeId,
    });

    req.flash('success', `Đã cập nhật nhân sự ${data.FullName}.`);
    return res.redirect('/staff');
  } catch (err) {
    if (err.validation) {
      const member = await staffModel.getById(id);
      return renderForm(req, res, member, err.message, 400);
    }
    console.error('Staff update error:', err);
    const member = await staffModel.getById(id);
    return renderForm(req, res, member, 'Không lưu được: ' + err.message, 400);
  }
}

async function renderForm(req, res, member, message, status = 400) {
  const supervisors = await staffModel.getSupervisorOptions(member.EmployeeID);
  return res.status(status).render('staff/form', {
    title: 'Chỉnh sửa nhân sự',
    user: req.session.user,
    member: { ...member, ...pickForm(req.body) },
    supervisors,
    errors: [message],
    isSelf: member.EmployeeID === req.session.user.employeeId,
    options: {
      roles: member.Role === 'Owner' ? [...staffModel.ROLES, 'Owner'] : staffModel.ROLES,
      statuses: staffModel.EMP_STATUSES,
      shifts: staffModel.SHIFTS,
    },
  });
}

function buildData(body = {}) {
  return {
    FullName: (body.FullName || '').trim(),
    Gender: body.Gender,
    DateOfBirth: body.DateOfBirth || null,
    Salary: body.Salary,
    Status: body.Status || 'Active',
    Role: body.Role,
    SupervisorID: body.SupervisorID || null,
    Phone: (body.Phone || '').trim(),
    Username: (body.Username || '').trim(),
    Password: body.Password,
    ConfirmPassword: body.ConfirmPassword,
    Shift: body.Shift,
    ServiceArea: (body.ServiceArea || '').trim(),
    HourlyRate: body.HourlyRate,
    Department: (body.Department || '').trim(),
    BonusRate: body.BonusRate,
    KitchenStation: (body.KitchenStation || '').trim(),
    KitchenShift: body.KitchenShift,
  };
}

async function renderCreate(req, res, form = {}, errors = null, status = 200) {
  const supervisors = await staffModel.getSupervisorOptions(null);
  return res.status(status).render('staff/create', {
    title: 'Tạo tài khoản nhân viên',
    user: req.session.user,
    form,
    supervisors,
    errors,
    options: {
      roles: staffModel.ROLES,
      statuses: staffModel.EMP_STATUSES,
      shifts: staffModel.SHIFTS,
    },
  });
}

async function showCreateForm(req, res) {
  return renderCreate(req, res, { Role: 'Waiter', Shift: 'Morning', KitchenShift: 'Morning' });
}

async function create(req, res) {
  const data = buildData(req.body);
  try {
    const result = await staffModel.createEmployee(data);
    req.flash('success', `Đã tạo tài khoản @${result.username} cho ${data.FullName} (${result.employeeCode}). Hãy giao mật khẩu cho nhân viên.`);
    return res.redirect('/staff');
  } catch (err) {
    if (err.validation) return renderCreate(req, res, data, err.validation, 400);
    return renderCreate(req, res, data, [err.message], 400);
  }
}

async function terminate(req, res) {
  const id = parseInt(req.params.id);
  try {
    const result = await staffModel.terminateEmployee(id, {
      category: req.body.ReasonCategory,
      detail: req.body.ReasonDetail,
      managerId: req.session.user.employeeId,
      actorRole: req.session.user.role,
    });
    req.flash('success', `Đã thu hồi tài khoản của ${result.name}. Lý do nghỉ việc đã được lưu vào hồ sơ.`);
  } catch (err) {
    req.flash('danger', 'Không thu hồi được tài khoản: ' + err.message);
  }
  return res.redirect('/staff');
}

// POST /staff/:id/purge — xoá dữ liệu tài khoản nhân viên đã nghỉ
async function purge(req, res) {
  const id = parseInt(req.params.id);
  try {
    const result = await staffModel.purgeEmployee(id, { role: req.session.user.role });
    req.flash(
      'success',
      result.profileDeleted
        ? `Đã xoá toàn bộ tài khoản và hồ sơ của ${result.name}.`
        : `Đã xoá tài khoản đăng nhập của ${result.name}. Hồ sơ nhân sự được giữ lại vì còn hoá đơn / phiếu nhập lịch sử.`
    );
  } catch (err) {
    req.flash('danger', 'Không xoá được dữ liệu tài khoản: ' + err.message);
  }
  return res.redirect('/staff');
}

function pickForm(body = {}) {
  return {
    FullName: body.FullName,
    Salary: body.Salary,
    Status: body.Status,
    Role: body.Role,
    SupervisorID: body.SupervisorID || null,
    Phone: body.Phone,
    Shift: body.Shift,
    ServiceArea: body.ServiceArea,
    HourlyRate: body.HourlyRate,
    Department: body.Department,
    BonusRate: body.BonusRate,
    KitchenStation: body.KitchenStation,
    KitchenShift: body.KitchenShift,
  };
}

module.exports = { index, showCreateForm, create, showEditForm, update, terminate, purge };
