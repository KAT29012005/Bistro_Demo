// ============================================================
// models/menu_item.model.js
// Model cho MENU_ITEM + CATEGORY + MENU_ITEM_TAG
// Yêu cầu Phần 3.3: CRUD (1đ) + Filter+Sort (1đ)
// ============================================================
const db = require('../config/db.config');

// Lấy danh sách món với filter + sort + pagination (Phần 3.3 - Truy xuất 1đ)
async function getAll({ category_id, name_search, sort_by, sort_order, page = 1, limit = 10 }) {
  const allowedSortColumns = ['ItemName', 'Price', 'CreatedAt', 'ItemCode'];
  const safeSortBy = allowedSortColumns.includes(sort_by) ? sort_by : 'ItemName';
  const safeSortOrder = sort_order === 'desc' ? 'DESC' : 'ASC';

  const offset = (Math.max(1, page) - 1) * limit;
  const conditions = [];
  const params = [];

  if (category_id) {
    conditions.push('mi.CategoryID = ?');
    params.push(category_id);
  }
  if (name_search) {
    conditions.push('(mi.ItemName LIKE ? OR mi.ItemCode LIKE ?)');
    params.push(`%${name_search}%`, `%${name_search}%`);
  }
  // Chỉ hiển thị Available + Unavailable (cả 2)
  // (Không filter status để admin thấy hết)

  const whereClause = conditions.length > 0 ? 'WHERE ' + conditions.join(' AND ') : '';

  const sql = `
    SELECT
      mi.ItemID, mi.ItemCode, mi.ItemName, mi.Description, mi.Note, mi.Price, mi.Cost,
      mi.Status, mi.ImageURL, mi.CreatedAt,
      c.CategoryID, c.CategoryName,
      (SELECT GROUP_CONCAT(TagName SEPARATOR ', ')
       FROM MENU_ITEM_TAG WHERE ItemID = mi.ItemID) AS Tags
    FROM MENU_ITEM mi
    LEFT JOIN CATEGORY c ON c.CategoryID = mi.CategoryID
    ${whereClause}
    ORDER BY ${safeSortBy} ${safeSortOrder}
    LIMIT ? OFFSET ?
  `;
  const [rows] = await db.query(sql, [...params, limit, offset]);

  // Đếm tổng số dòng (cho pagination)
  const countSql = `
    SELECT COUNT(*) AS total
    FROM MENU_ITEM mi
    ${whereClause}
  `;
  const [countRows] = await db.query(countSql, params);
  const total = countRows[0].total;

  return {
    items: rows,
    total,
    page: Number(page),
    limit: Number(limit),
    totalPages: Math.ceil(total / limit),
  };
}

// Lấy chi tiết 1 món - JOIN 2 bảng (MENU_ITEM + CATEGORY + INGREDIENT) - yêu cầu Phần 3.3: màn hình ≥2 bảng
async function getById(id) {
  const [itemRows] = await db.query(
    `SELECT mi.*, c.CategoryID, c.CategoryName
     FROM MENU_ITEM mi
     JOIN CATEGORY c ON c.CategoryID = mi.CategoryID
     WHERE mi.ItemID = ?`,
    [id]
  );
  if (itemRows.length === 0) return null;
  const item = itemRows[0];

  // Tags (multi-valued)
  const [tagRows] = await db.query(
    'SELECT TagName FROM MENU_ITEM_TAG WHERE ItemID = ? ORDER BY TagName',
    [id]
  );
  item.Tags = tagRows.map(r => r.TagName);

  // Nguyên liệu cần cho món (REQUIRES_INGREDIENT) - hiển thị BOM
  const [ingredientRows] = await db.query(
    `SELECT ri.IngredientID, ing.IngredientName, ing.Unit,
            ri.QuantityRequired, ing.StockQuantity, ing.MinStockLevel
     FROM REQUIRES_INGREDIENT ri
     JOIN INGREDIENT ing ON ing.IngredientID = ri.IngredientID
     WHERE ri.ItemID = ?
     ORDER BY ing.IngredientName`,
    [id]
  );
  item.Ingredients = ingredientRows;

  // Số lần món đã được đặt (ORDER_LINE)
  const [orderStats] = await db.query(
    `SELECT
       COUNT(*) AS TimesOrdered,
       COALESCE(SUM(Quantity), 0) AS TotalQuantitySold,
       COALESCE(SUM(SubTotal), 0) AS TotalRevenue
     FROM ORDER_LINE ol
     JOIN ORDER_TICKET o ON o.OrderID = ol.OrderID
     WHERE ol.ItemID = ? AND o.Status IN ('Paid','Served')`,
    [id]
  );
  item.Stats = orderStats[0];

  return item;
}

// Tạo món mới (Phần 3.3 - CRUD Create)
async function create(data) {
  const { CategoryID, ItemName, Description, Note, Price, Cost, Status, ImageURL } = data;
  // ItemCode sẽ tự sinh bởi trigger trg_menu_item_before_insert
  const [result] = await db.query(
    `INSERT INTO MENU_ITEM (ItemCode, CategoryID, ItemName, Description, Note, Price, Cost, Status, ImageURL)
     VALUES (NULL, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [CategoryID, ItemName, Description || null, Note || null, Price, Cost || 0, Status || 'Available', ImageURL || null]
  );
  return result.insertId;
}

// Cập nhật món (Phần 3.3 - CRUD Update)
async function update(id, data) {
  const { CategoryID, ItemName, Description, Note, Price, Cost, Status, ImageURL } = data;
  const [result] = await db.query(
    `UPDATE MENU_ITEM
     SET CategoryID = ?, ItemName = ?, Description = ?, Note = ?, Price = ?, Cost = ?, Status = ?, ImageURL = ?
     WHERE ItemID = ?`,
    [CategoryID, ItemName, Description || null, Note || null, Price, Cost || 0, Status, ImageURL || null, id]
  );
  return result.affectedRows > 0;
}

// Xóa món (Phần 3.3 - CRUD Delete)
async function remove(id) {
  // Kiểm tra ràng buộc: nếu món đã có trong ORDER_LINE thì không xóa
  const [refs] = await db.query(
    'SELECT COUNT(*) AS cnt FROM ORDER_LINE WHERE ItemID = ?',
    [id]
  );
  if (refs[0].cnt > 0) {
    throw new Error(`Không thể xóa món đã có trong ${refs[0].cnt} đơn hàng. Hãy đặt Status='Unavailable' thay vì xóa.`);
  }
  const [result] = await db.query('DELETE FROM MENU_ITEM WHERE ItemID = ?', [id]);
  return result.affectedRows > 0;
}

// Lấy danh mục (cho dropdown)
async function getAllCategories() {
  const [rows] = await db.query(
    `SELECT CategoryID, CategoryName, ParentCategoryID
     FROM CATEGORY
     ORDER BY SortOrder, CategoryName`
  );
  return rows;
}

// Cập nhật tags
async function updateTags(itemId, tags) {
  await db.query('DELETE FROM MENU_ITEM_TAG WHERE ItemID = ?', [itemId]);
  if (tags && tags.length > 0) {
    const values = tags.map(t => [itemId, t.trim()]).filter(v => v[1]);
    if (values.length > 0) {
      await db.query(
        'INSERT INTO MENU_ITEM_TAG (ItemID, TagName) VALUES ?',
        [values]
      );
    }
  }
}

module.exports = {
  getAll,
  getById,
  create,
  update,
  remove,
  getAllCategories,
  updateTags,
};
