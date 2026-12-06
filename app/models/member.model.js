// ============================================================
// models/member.model.js
// Hội viên (CUSTOMER) + hạng thành viên (MEMBER_TIER)
//
//   - Thu ngân: tra cứu theo số điện thoại, tạo hội viên mới,
//     xem hồ sơ (chi tiêu, điểm, hạng, ưu đãi, sinh nhật).
//   - Quản lý / Chủ doanh nghiệp: xem tổng số hội viên, tổng chi tiêu
//     và chi tiêu của từng hội viên.
//
// Điểm và hạng được cộng dồn khi hoá đơn được thu tiền
// (order.model.checkout / confirmTransfer gọi applySpend()).
// ============================================================
const db = require('../config/db.config');

const TIER_SELECT = `
  SELECT TierCode, TierName, MinSpend, DiscountPercent, PointsPer10000, Perks, SortOrder
    FROM MEMBER_TIER
   ORDER BY MinSpend ASC`;

const MEMBER_SELECT = `
  SELECT c.CustomerID, c.CustomerName, c.Phone, c.Birthday, c.Email, c.Address,
         c.LoyaltyPoints, c.TotalSpent, c.TierCode, c.MemberNote,
         c.RegisteredAt, c.Status,
         COALESCE(t.TierName, 'Đồng')            AS TierName,
         COALESCE(t.DiscountPercent, 0)          AS TierDiscount,
         COALESCE(t.Perks, '')                   AS TierPerks,
         COALESCE(t.MinSpend, 0)                 AS TierMinSpend,
         (SELECT COUNT(*) FROM ORDER_TICKET o WHERE o.CustomerID = c.CustomerID) AS OrderCount,
         (SELECT MAX(o.OrderDate) FROM ORDER_TICKET o WHERE o.CustomerID = c.CustomerID) AS LastVisit,
         (SELECT COALESCE(SUM(i.FinalAmount), 0)
            FROM INVOICE i JOIN ORDER_TICKET o ON o.OrderID = i.OrderID
           WHERE o.CustomerID = c.CustomerID AND i.PaymentStatus = 'Paid') AS PaidTotal,
         CASE WHEN c.Birthday IS NOT NULL
               AND DATE_FORMAT(c.Birthday, '%m-%d') = DATE_FORMAT(CURDATE(), '%m-%d')
              THEN 1 ELSE 0 END AS IsBirthdayToday
    FROM CUSTOMER c
    LEFT JOIN MEMBER_TIER t ON t.TierCode = c.TierCode`;

async function getTiers() {
  const [rows] = await db.query(TIER_SELECT);
  return rows.map(r => ({
    ...r,
    MinSpend: Number(r.MinSpend),
    DiscountPercent: Number(r.DiscountPercent),
    PointsPer10000: Number(r.PointsPer10000),
  }));
}

// Hạng tương ứng với một mức chi tiêu
async function tierForSpend(totalSpent) {
  const [rows] = await db.query(
    `SELECT TierCode, TierName, MinSpend, DiscountPercent, Perks
       FROM MEMBER_TIER
      WHERE MinSpend <= ?
      ORDER BY MinSpend DESC LIMIT 1`,
    [Number(totalSpent) || 0]
  );
  return rows[0] || { TierCode: 'BRONZE', TierName: 'Đồng', MinSpend: 0, DiscountPercent: 0, Perks: '' };
}

// Danh sách hội viên có tìm kiếm + lọc hạng + phân trang
async function getAll({ q = '', tier = '', page = 1, limit = 20 } = {}) {
  const conditions = [];
  const params = [];

  if (q && q.trim()) {
    conditions.push('(c.CustomerName LIKE ? OR c.Phone LIKE ? OR c.Email LIKE ?)');
    const like = `%${q.trim()}%`;
    params.push(like, like, like);
  }
  if (tier) {
    conditions.push('c.TierCode = ?');
    params.push(tier);
  }

  const where = conditions.length ? 'WHERE ' + conditions.join(' AND ') : '';
  const safePage = Math.max(1, Number(page) || 1);
  const offset = (safePage - 1) * limit;

  const [rows] = await db.query(
    `${MEMBER_SELECT} ${where}
      ORDER BY c.TotalSpent DESC, c.CustomerName
      LIMIT ? OFFSET ?`,
    [...params, limit, offset]
  );
  const [[count]] = await db.query(
    `SELECT COUNT(*) AS Total FROM CUSTOMER c ${where}`,
    params
  );

  return {
    members: rows.map(normalise),
    total: Number(count.Total) || 0,
    page: safePage,
    totalPages: Math.max(1, Math.ceil((Number(count.Total) || 0) / limit)),
    limit,
  };
}

function normalise(row) {
  if (!row) return null;
  return {
    ...row,
    TotalSpent: Number(row.TotalSpent) || 0,
    PaidTotal: Number(row.PaidTotal) || 0,
    LoyaltyPoints: Number(row.LoyaltyPoints) || 0,
    TierDiscount: Number(row.TierDiscount) || 0,
    TierMinSpend: Number(row.TierMinSpend) || 0,
    OrderCount: Number(row.OrderCount) || 0,
    IsBirthdayToday: Number(row.IsBirthdayToday) === 1,
  };
}

async function getById(id) {
  const [rows] = await db.query(`${MEMBER_SELECT} WHERE c.CustomerID = ?`, [id]);
  if (!rows.length) return null;
  const member = normalise(rows[0]);

  const [orders] = await db.query(
    `SELECT o.OrderID, o.OrderNo, o.OrderDate, o.Status, o.TotalAmount,
            i.InvoiceNumber, i.FinalAmount, i.PaymentStatus
       FROM ORDER_TICKET o
       LEFT JOIN INVOICE i ON i.OrderID = o.OrderID
      WHERE o.CustomerID = ?
      ORDER BY o.OrderDate DESC
      LIMIT 12`,
    [id]
  );
  member.Orders = orders;

  // Hạng kế tiếp để hiển thị tiến độ
  const tiers = await getTiers();
  const next = tiers.find(t => t.MinSpend > member.TotalSpent) || null;
  member.NextTier = next;
  member.ToNextTier = next ? Math.max(0, next.MinSpend - member.TotalSpent) : 0;
  member.ProgressPercent = next
    ? Math.min(100, Math.round((member.TotalSpent / next.MinSpend) * 100))
    : 100;

  return member;
}

async function getByPhone(phone) {
  if (!phone) return null;
  const clean = String(phone).replace(/[^0-9+]/g, '');
  if (clean.length < 8) return null;
  const [rows] = await db.query(
    `${MEMBER_SELECT}
      WHERE REPLACE(REPLACE(REPLACE(c.Phone, ' ', ''), '.', ''), '-', '') = ?
      LIMIT 1`,
    [clean]
  );
  return rows.length ? normalise(rows[0]) : null;
}

function validate({ CustomerName, Phone, Birthday, Email }) {
  const errors = [];
  if (!CustomerName || CustomerName.trim().length < 2) {
    errors.push('Tên hội viên phải từ 2 ký tự');
  }
  const cleanPhone = String(Phone || '').replace(/[^0-9+]/g, '');
  if (!/^0[0-9]{9,10}$/.test(cleanPhone) && !/^\+?[0-9]{9,15}$/.test(cleanPhone)) {
    errors.push('Số điện thoại không hợp lệ (10–11 số, bắt đầu bằng 0)');
  }
  if (Birthday) {
    const d = new Date(Birthday);
    if (isNaN(d.getTime())) errors.push('Ngày sinh không hợp lệ');
    else if (d > new Date()) errors.push('Ngày sinh không được ở tương lai');
  }
  if (Email && !/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(String(Email).trim())) {
    errors.push('Email không hợp lệ');
  }
  return errors;
}

// Tạo hội viên mới (thu ngân được phép)
async function create({ CustomerName, Phone, Birthday, Email, Address, MemberNote }) {
  const data = {
    CustomerName: (CustomerName || '').trim(),
    Phone: String(Phone || '').replace(/[^0-9+]/g, ''),
    Birthday: Birthday || null,
    Email: (Email || '').trim() || null,
    Address: (Address || '').trim() || null,
    MemberNote: (MemberNote || '').trim() || null,
  };

  const errors = validate(data);
  if (errors.length) {
    const err = new Error(errors.join('; '));
    err.validation = errors;
    throw err;
  }

  const existing = await getByPhone(data.Phone);
  if (existing) {
    const err = new Error(
      `Số điện thoại ${data.Phone} đã là hội viên của ${existing.CustomerName}. Hãy tra cứu thay vì tạo mới.`
    );
    err.validation = [err.message];
    throw err;
  }

  const [result] = await db.query(
    `INSERT INTO CUSTOMER (CustomerName, Phone, Birthday, Email, Address, LoyaltyPoints, TotalSpent, TierCode, MemberNote, Status)
     VALUES (?, ?, ?, ?, ?, 0, 0, 'BRONZE', ?, 'Active')`,
    [data.CustomerName, data.Phone, data.Birthday, data.Email, data.Address, data.MemberNote]
  );
  return result.insertId;
}

async function update(id, { CustomerName, Phone, Birthday, Email, Address, MemberNote, Status }) {
  const errors = validate({ CustomerName, Phone, Birthday, Email });
  if (errors.length) {
    const err = new Error(errors.join('; '));
    err.validation = errors;
    throw err;
  }

  const cleanPhone = String(Phone || '').replace(/[^0-9+]/g, '');
  const [dup] = await db.query(
    `SELECT CustomerID, CustomerName FROM CUSTOMER
      WHERE CustomerID <> ?
        AND REPLACE(REPLACE(REPLACE(Phone, ' ', ''), '.', ''), '-', '') = ?`,
    [id, cleanPhone]
  );
  if (dup.length) {
    const err = new Error(`Số điện thoại đã thuộc hội viên ${dup[0].CustomerName}`);
    err.validation = [err.message];
    throw err;
  }

  await db.query(
    `UPDATE CUSTOMER
        SET CustomerName = ?, Phone = ?, Birthday = ?, Email = ?, Address = ?,
            MemberNote = ?, Status = ?
      WHERE CustomerID = ?`,
    [
      CustomerName.trim(), cleanPhone, Birthday || null,
      (Email || '').trim() || null, (Address || '').trim() || null,
      (MemberNote || '').trim() || null,
      Status === 'Inactive' ? 'Inactive' : 'Active',
      id,
    ]
  );
  return true;
}

// ------------------------------------------------------------------
// Cộng chi tiêu + điểm + nâng hạng cho hội viên (gọi trong transaction
// thanh toán, sau khi hoá đơn đã ở trạng thái Paid).
// ------------------------------------------------------------------
async function applySpend(conn, customerId, amount) {
  if (!customerId) return null;
  const value = Number(amount) || 0;
  if (value <= 0) return null;

  const [[customer]] = await conn.query(
    'SELECT CustomerID, TotalSpent, LoyaltyPoints, TierCode FROM CUSTOMER WHERE CustomerID = ? FOR UPDATE',
    [customerId]
  );
  if (!customer) return null;

  const totalSpent = Number(customer.TotalSpent) + value;
  const [tierRows] = await conn.query(
    `SELECT TierCode, PointsPer10000 FROM MEMBER_TIER
      WHERE MinSpend <= ? ORDER BY MinSpend DESC LIMIT 1`,
    [totalSpent]
  );
  const tier = tierRows[0] || { TierCode: 'BRONZE', PointsPer10000: 1 };
  const gained = Math.floor(value / 10000) * (Number(tier.PointsPer10000) || 1);

  await conn.query(
    `UPDATE CUSTOMER
        SET TotalSpent = ?, LoyaltyPoints = LoyaltyPoints + ?, TierCode = ?
      WHERE CustomerID = ?`,
    [totalSpent, gained, tier.TierCode, customerId]
  );

  return {
    totalSpent,
    gained,
    tierCode: tier.TierCode,
    upgraded: tier.TierCode !== customer.TierCode,
  };
}

// Ưu đãi đang áp dụng cho 1 khách hàng (dùng ở trang thanh toán)
async function getBenefits(customerId) {
  if (!customerId) return null;
  const member = await getById(customerId);
  if (!member) return null;
  return {
    member,
    tierDiscount: member.TierDiscount,
    birthday: member.IsBirthdayToday,
    birthdayDiscount: member.IsBirthdayToday ? 5 : 0,
    perks: member.TierPerks,
  };
}

// Thống kê cho quản lý / chủ doanh nghiệp
async function getStats() {
  const [[overall]] = await db.query(
    `SELECT COUNT(*) AS MemberCount,
            COALESCE(SUM(TotalSpent), 0) AS TotalSpent,
            COALESCE(AVG(TotalSpent), 0) AS AvgSpent,
            SUM(CASE WHEN MONTH(RegisteredAt) = MONTH(CURDATE())
                      AND YEAR(RegisteredAt) = YEAR(CURDATE()) THEN 1 ELSE 0 END) AS NewThisMonth,
            SUM(CASE WHEN Birthday IS NOT NULL
                      AND DATE_FORMAT(Birthday, '%m') = DATE_FORMAT(CURDATE(), '%m')
                     THEN 1 ELSE 0 END) AS BirthdaysThisMonth
       FROM CUSTOMER
      WHERE Status = 'Active'`
  );

  const [byTier] = await db.query(
    `SELECT t.TierCode, t.TierName, t.MinSpend, t.DiscountPercent, t.SortOrder,
            COUNT(c.CustomerID) AS Members,
            COALESCE(SUM(c.TotalSpent), 0) AS Spend
       FROM MEMBER_TIER t
       LEFT JOIN CUSTOMER c ON c.TierCode = t.TierCode AND c.Status = 'Active'
      GROUP BY t.TierCode, t.TierName, t.MinSpend, t.DiscountPercent, t.SortOrder
      ORDER BY t.MinSpend`
  );

  const [top] = await db.query(
    `SELECT c.CustomerID, c.CustomerName, c.Phone, c.TotalSpent, c.LoyaltyPoints,
            c.TierCode, COALESCE(t.TierName, 'Đồng') AS TierName
       FROM CUSTOMER c
       LEFT JOIN MEMBER_TIER t ON t.TierCode = c.TierCode
      WHERE c.Status = 'Active'
      ORDER BY c.TotalSpent DESC
      LIMIT 8`
  );

  return {
    memberCount: Number(overall.MemberCount) || 0,
    totalSpent: Number(overall.TotalSpent) || 0,
    avgSpent: Number(overall.AvgSpent) || 0,
    newThisMonth: Number(overall.NewThisMonth) || 0,
    birthdaysThisMonth: Number(overall.BirthdaysThisMonth) || 0,
    byTier: byTier.map(t => ({
      ...t,
      Members: Number(t.Members) || 0,
      Spend: Number(t.Spend) || 0,
      MinSpend: Number(t.MinSpend) || 0,
      DiscountPercent: Number(t.DiscountPercent) || 0,
    })),
    top: top.map(t => ({ ...t, TotalSpent: Number(t.TotalSpent) || 0, LoyaltyPoints: Number(t.LoyaltyPoints) || 0 })),
  };
}

module.exports = {
  getTiers,
  tierForSpend,
  getAll,
  getById,
  getByPhone,
  create,
  update,
  applySpend,
  getBenefits,
  getStats,
  validate,
};
