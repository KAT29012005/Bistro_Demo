// ============================================================
// models/recipe.model.js
// Công thức nguyên liệu (BOM) của từng món — bảng REQUIRES_INGREDIENT
// Quản lý xem/sửa định lượng; số phần còn làm được tính từ tồn kho.
// ============================================================
const db = require('../config/db.config');

// Toàn bộ món + công thức (gộp theo món) + số phần còn làm được
async function getAll() {
  const [items] = await db.query(
    `SELECT mi.ItemID, mi.ItemCode, mi.ItemName, mi.Price, mi.Cost, mi.Status,
            COALESCE(c.CategoryName, '—') AS CategoryName, c.CategoryID
       FROM MENU_ITEM mi
       LEFT JOIN CATEGORY c ON c.CategoryID = mi.CategoryID
      ORDER BY c.SortOrder, c.CategoryName, mi.ItemName`
  );

  if (items.length === 0) return [];

  const ids = items.map(i => i.ItemID);
  const [lines] = await db.query(
    `SELECT ri.ItemID, ri.IngredientID, ri.QuantityRequired, ri.Unit,
            ing.IngredientName, ing.StockQuantity, ing.MinStockLevel, ing.UnitCost
       FROM REQUIRES_INGREDIENT ri
       JOIN INGREDIENT ing ON ing.IngredientID = ri.IngredientID
      WHERE ri.ItemID IN (?)
      ORDER BY ing.IngredientName`,
    [ids]
  );

  const byItem = new Map();
  for (const line of lines) {
    if (!byItem.has(line.ItemID)) byItem.set(line.ItemID, []);
    byItem.get(line.ItemID).push(line);
  }

  return items.map(item => {
    const recipe = byItem.get(item.ItemID) || [];
    // Số phần còn làm được = phần nhỏ nhất của (tồn kho / định lượng)
    let servings = recipe.length > 0 ? Infinity : 0;
    let shortCount = 0;
    for (const line of recipe) {
      const qty = Number(line.QuantityRequired);
      const stock = Number(line.StockQuantity);
      if (qty > 0) servings = Math.min(servings, Math.floor(stock / qty));
      if (stock < qty) shortCount += 1;
    }
    return {
      ...item,
      Ingredients: recipe,
      IngredientCount: recipe.length,
      ServingsAvailable: Number.isFinite(servings) ? servings : 0,
      ShortCount: shortCount,
      RecipeCost: recipe.reduce(
        (s, l) => s + Number(l.QuantityRequired) * Number(l.UnitCost),
        0
      ),
    };
  });
}

async function getById(id) {
  const [rows] = await db.query(
    `SELECT mi.*, COALESCE(c.CategoryName, '—') AS CategoryName
       FROM MENU_ITEM mi
       LEFT JOIN CATEGORY c ON c.CategoryID = mi.CategoryID
      WHERE mi.ItemID = ?`,
    [id]
  );
  if (rows.length === 0) return null;
  return rows[0];
}

async function getRecipeLines(itemId) {
  const [rows] = await db.query(
    `SELECT ri.IngredientID, ri.QuantityRequired, ri.Unit,
            ing.IngredientName, ing.StockQuantity, ing.MinStockLevel, ing.UnitCost
       FROM REQUIRES_INGREDIENT ri
       JOIN INGREDIENT ing ON ing.IngredientID = ri.IngredientID
      WHERE ri.ItemID = ?
      ORDER BY ing.IngredientName`,
    [itemId]
  );
  return rows;
}

async function getIngredients() {
  const [rows] = await db.query(
    `SELECT IngredientID, IngredientName, Unit, StockQuantity, MinStockLevel, UnitCost
       FROM INGREDIENT ORDER BY IngredientName`
  );
  return rows;
}

// Thay toàn bộ công thức của 1 món trong 1 transaction
async function replaceRecipe(itemId, lines) {
  const clean = (lines || [])
    .map(l => ({
      IngredientID: Number(l.IngredientID),
      Quantity: Number(l.Quantity),
      Unit: (l.Unit || '').trim(),
    }))
    .filter(l => l.IngredientID > 0 && l.Quantity > 0);

  const conn = await db.getConnection();
  try {
    await conn.beginTransaction();
    await conn.query('DELETE FROM REQUIRES_INGREDIENT WHERE ItemID = ?', [itemId]);

    for (const line of clean) {
      // Đơn vị lấy theo đơn vị của nguyên liệu trong kho
      const [[ing]] = await conn.query(
        'SELECT Unit FROM INGREDIENT WHERE IngredientID = ?',
        [line.IngredientID]
      );
      if (!ing) throw new Error('Nguyên liệu không tồn tại');
      await conn.query(
        `INSERT INTO REQUIRES_INGREDIENT (ItemID, IngredientID, QuantityRequired, Unit)
         VALUES (?, ?, ?, ?)`,
        [itemId, line.IngredientID, line.Quantity, line.Unit || ing.Unit]
      );
    }

    await conn.commit();
    return clean.length;
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
}

module.exports = { getAll, getById, getRecipeLines, getIngredients, replaceRecipe };
