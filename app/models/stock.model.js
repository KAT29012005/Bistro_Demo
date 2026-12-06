// ============================================================
// models/stock.model.js
// Kho nguyên liệu + phiếu nhập hàng (chỉ Manager được ghi)
// Luồng: tạo phiếu nhập (Pending) -> nhận hàng (Received) -> cộng tồn kho.
// Nếu trigger trg_purchase_order_after_update tồn tại thì để CSDL tự cộng,
// ngược lại ứng dụng cộng trong cùng transaction (tránh cộng hai lần).
// ============================================================
const db = require('../config/db.config');
const { hasTrigger } = require('../config/schema.util');

async function getAllIngredients({ lowOnly = false } = {}) {
  const [rows] = await db.query(
    `SELECT ing.IngredientID, ing.IngredientName, ing.Unit,
            ing.Category, ing.MaxStockLevel,
            ing.StockQuantity, ing.MinStockLevel, ing.UnitCost, ing.LastUpdated,
            COALESCE(sup.SupplierName, 'Chưa gán') AS SupplierName,
            ing.SupplierID,
            CASE
              WHEN ing.StockQuantity < ing.MinStockLevel THEN 'CRITICAL'
              WHEN ing.StockQuantity < ing.MinStockLevel * 1.5 THEN 'WARNING'
              ELSE 'OK'
            END AS StockStatus
       FROM INGREDIENT ing
       LEFT JOIN SUPPLIER sup ON sup.SupplierID = ing.SupplierID
      ${lowOnly ? 'WHERE ing.StockQuantity < ing.MinStockLevel * 1.5' : ''}
      ORDER BY
        CASE ing.Category
          WHEN 'Nguyên liệu đồ ăn' THEN 1
          WHEN 'Nguyên liệu nước' THEN 2
          WHEN 'Gia vị & phụ liệu' THEN 3
          ELSE 4
        END,
        CASE
          WHEN ing.StockQuantity < ing.MinStockLevel THEN 0
          WHEN ing.StockQuantity < ing.MinStockLevel * 1.5 THEN 1
          ELSE 2
        END,
        ing.IngredientName`
  );
  return rows;
}

async function getSuppliers() {
  const [rows] = await db.query(
    `SELECT SupplierID, SupplierName, Phone, Email
       FROM SUPPLIER WHERE Status='Active' ORDER BY SupplierName`
  );
  return rows;
}

async function getPurchaseOrders(limit = 20) {
  const [rows] = await db.query(
    `SELECT po.POID, po.POCode, po.OrderDate, po.ExpectedDate, po.ReceivedDate,
            po.Status, po.TotalAmount, po.Note,
            sup.SupplierName,
            e.FullName AS CreatedByName,
            (SELECT COUNT(*) FROM CONTAINS_INGREDIENT ci WHERE ci.POID = po.POID) AS LineCount
       FROM PURCHASE_ORDER po
       JOIN SUPPLIER sup  ON sup.SupplierID = po.SupplierID
       JOIN EMPLOYEE e    ON e.EmployeeID = po.CreatedBy
      ORDER BY po.OrderDate DESC, po.POID DESC
      LIMIT ?`,
    [limit]
  );
  return rows;
}

// Chi tiết từng dòng của nhiều phiếu nhập (để hiện ngay trong danh sách)
async function getPurchaseOrderLines(poIds) {
  if (!poIds || poIds.length === 0) return new Map();
  const [rows] = await db.query(
    `SELECT ci.POID, ci.IngredientID, ci.QuantityOrdered, ci.UnitCost, ci.SubTotal,
            ing.IngredientName, ing.Unit, ing.StockQuantity
       FROM CONTAINS_INGREDIENT ci
       JOIN INGREDIENT ing ON ing.IngredientID = ci.IngredientID
      WHERE ci.POID IN (?)
      ORDER BY ing.IngredientName`,
    [poIds]
  );
  const map = new Map();
  for (const row of rows) {
    if (!map.has(row.POID)) map.set(row.POID, []);
    map.get(row.POID).push({
      ...row,
      QuantityOrdered: Number(row.QuantityOrdered) || 0,
      UnitCost: Number(row.UnitCost) || 0,
      SubTotal: Number(row.SubTotal) || 0,
      StockQuantity: Number(row.StockQuantity) || 0,
    });
  }
  return map;
}

async function getPurchaseOrder(id) {
  const [poRows] = await db.query(
    `SELECT po.*, sup.SupplierName, e.FullName AS CreatedByName
       FROM PURCHASE_ORDER po
       JOIN SUPPLIER sup ON sup.SupplierID = po.SupplierID
       JOIN EMPLOYEE e   ON e.EmployeeID = po.CreatedBy
      WHERE po.POID = ?`,
    [id]
  );
  if (poRows.length === 0) return null;
  const po = poRows[0];

  const [lines] = await db.query(
    `SELECT ci.IngredientID, ci.QuantityOrdered, ci.UnitCost, ci.SubTotal,
            ing.IngredientName, ing.Unit, ing.StockQuantity
       FROM CONTAINS_INGREDIENT ci
       JOIN INGREDIENT ing ON ing.IngredientID = ci.IngredientID
      WHERE ci.POID = ?
      ORDER BY ing.IngredientName`,
    [id]
  );
  po.Lines = lines;
  return po;
}

function validateRestock(data) {
  const errors = [];
  if (!data.SupplierID) errors.push('Vui lòng chọn nhà cung cấp');
  const lines = (data.Lines || []).filter(l => l.IngredientID);
  if (lines.length === 0) errors.push('Phiếu nhập phải có ít nhất 1 nguyên liệu');

  const seen = new Set();
  lines.forEach((line, idx) => {
    const qty = Number(line.Quantity);
    const cost = Number(line.UnitCost);
    if (seen.has(String(line.IngredientID))) errors.push(`Dòng ${idx + 1}: nguyên liệu bị lặp`);
    seen.add(String(line.IngredientID));
    if (!isFinite(qty) || qty <= 0) errors.push(`Dòng ${idx + 1}: số lượng phải lớn hơn 0`);
    if (!isFinite(cost) || cost < 0) errors.push(`Dòng ${idx + 1}: đơn giá không hợp lệ`);
  });

  return errors;
}

// Tạo phiếu nhập hàng + chi tiết (trạng thái Pending)
async function createPurchaseOrder({ SupplierID, CreatedBy, ExpectedDate, Note, Lines }) {
  const errors = validateRestock({ SupplierID, Lines });
  if (errors.length > 0) {
    const err = new Error(errors.join('; '));
    err.validation = errors;
    throw err;
  }

  const cleanLines = Lines
    .filter(l => l.IngredientID)
    .map(l => ({
      IngredientID: Number(l.IngredientID),
      Quantity: Number(l.Quantity),
      UnitCost: Number(l.UnitCost),
    }));

  const triggerCode = await hasTrigger('trg_purchase_order_before_insert');

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    let poCode = null;
    if (!triggerCode) {
      const [codeRows] = await conn.query(
        `SELECT CONCAT('PO', YEAR(CURDATE()), '-',
                 LPAD(COALESCE(MAX(CAST(SUBSTRING_INDEX(POCode, '-', -1) AS UNSIGNED)), 0) + 1, 3, '0')) AS Code
           FROM PURCHASE_ORDER
          WHERE YEAR(OrderDate) = YEAR(CURDATE())`
      );
      poCode = codeRows[0].Code;
    }

    const [poResult] = await conn.query(
      `INSERT INTO PURCHASE_ORDER (POCode, SupplierID, CreatedBy, ExpectedDate, Status, TotalAmount, Note)
       VALUES (?, ?, ?, ?, 'Pending', 0, ?)`,
      [poCode, Number(SupplierID), Number(CreatedBy), ExpectedDate || null, Note || null]
    );
    const poId = poResult.insertId;

    let total = 0;
    for (const line of cleanLines) {
      await conn.query(
        `INSERT INTO CONTAINS_INGREDIENT (POID, IngredientID, QuantityOrdered, UnitCost)
         VALUES (?, ?, ?, ?)`,
        [poId, line.IngredientID, line.Quantity, line.UnitCost]
      );
      total += line.Quantity * line.UnitCost;
    }

    await conn.query('UPDATE PURCHASE_ORDER SET TotalAmount = ? WHERE POID = ?', [total, poId]);

    await conn.commit();
    return { poId, code: poCode, total };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

// Nhận hàng: chuyển Pending/Approved -> Received và cộng tồn kho
async function receivePurchaseOrder(id) {
  const triggerStock = await hasTrigger('trg_purchase_order_after_update');

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();

    const [rows] = await conn.query(
      'SELECT POID, POCode, Status FROM PURCHASE_ORDER WHERE POID = ? FOR UPDATE',
      [id]
    );
    if (rows.length === 0) throw new Error('Phiếu nhập không tồn tại');
    const po = rows[0];
    if (po.Status === 'Received') throw new Error('Phiếu nhập này đã được nhận trước đó');
    if (po.Status === 'Cancelled') throw new Error('Phiếu nhập đã bị huỷ, không thể nhận hàng');

    await conn.query(
      `UPDATE PURCHASE_ORDER
          SET Status = 'Received', ReceivedDate = NOW()
        WHERE POID = ?`,
      [id]
    );

    if (!triggerStock) {
      await conn.query(
        `UPDATE INGREDIENT ing
           JOIN (
             SELECT IngredientID, SUM(QuantityOrdered) AS Qty, MAX(UnitCost) AS Cost
               FROM CONTAINS_INGREDIENT
              WHERE POID = ?
              GROUP BY IngredientID
           ) x ON x.IngredientID = ing.IngredientID
            SET ing.StockQuantity = ing.StockQuantity + x.Qty,
                ing.UnitCost = x.Cost,
                ing.LastUpdated = NOW()`,
        [id]
      );
    }

    await conn.commit();
    return po;
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

module.exports = {
  getAllIngredients,
  getSuppliers,
  getPurchaseOrders,
  getPurchaseOrderLines,
  getPurchaseOrder,
  validateRestock,
  createPurchaseOrder,
  receivePurchaseOrder,
};
