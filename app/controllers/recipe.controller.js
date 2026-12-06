// ============================================================
// controllers/recipe.controller.js
// Tab công thức nguyên liệu của từng món — chỉ Manager
// ============================================================
const recipeModel = require('../models/recipe.model');

async function index(req, res) {
  try {
    const [items, ingredients] = await Promise.all([
      recipeModel.getAll(),
      recipeModel.getIngredients(),
    ]);

    const summary = {
      items: items.length,
      withRecipe: items.filter(i => i.IngredientCount > 0).length,
      withoutRecipe: items.filter(i => i.IngredientCount === 0).length,
      shortItems: items.filter(i => i.IngredientCount > 0 && i.ShortCount > 0).length,
    };

    res.render('recipes/list', {
      title: 'Công thức món',
      user: req.session.user,
      items,
      ingredients,
      summary,
    });
  } catch (err) {
    console.error('Recipe index error:', err);
    res.status(500).render('errors/500', {
      title: 'Lỗi', user: req.session.user, error: { message: err.message },
    });
  }
}

async function show(req, res) {
  try {
    const id = parseInt(req.params.id);
    const [item, ingredients, lines] = await Promise.all([
      recipeModel.getById(id),
      recipeModel.getIngredients(),
      recipeModel.getRecipeLines(id),
    ]);
    if (!item) {
      return res.status(404).render('errors/404', {
        title: 'Không tìm thấy', user: req.session.user, url: req.url,
      });
    }

    res.render('recipes/form', {
      title: 'Công thức: ' + item.ItemName,
      user: req.session.user,
      item,
      ingredients,
      lines,
      errors: null,
    });
  } catch (err) {
    console.error('Recipe show error:', err);
    res.status(500).render('errors/500', {
      title: 'Lỗi', user: req.session.user, error: { message: err.message },
    });
  }
}

async function update(req, res) {
  const id = parseInt(req.params.id);
  // Hai mảng song song: chỉ những dòng được tích mới gửi lên (input SL bị disable khi bỏ tích)
  const pickedIds = [].concat(req.body.RecipeIngredient || []);
  const pickedQtys = [].concat(req.body.RecipeQuantity || []);

  try {
    const [item, ingredients] = await Promise.all([
      recipeModel.getById(id),
      recipeModel.getIngredients(),
    ]);
    if (!item) {
      return res.status(404).render('errors/404', {
        title: 'Không tìm thấy', user: req.session.user, url: req.url,
      });
    }

    const byId = new Map(ingredients.map(i => [String(i.IngredientID), i]));
    const errors = [];
    const lines = [];
    const seen = new Set();

    pickedIds.forEach((rawId, idx) => {
      const ing = byId.get(String(rawId));
      if (!ing) return;
      if (seen.has(String(rawId))) return;
      seen.add(String(rawId));

      const amount = Number(pickedQtys[idx]);
      if (!isFinite(amount) || amount <= 0) {
        errors.push(`“${ing.IngredientName}”: định lượng phải lớn hơn 0`);
        return;
      }
      lines.push({ IngredientID: ing.IngredientID, Quantity: amount, Unit: ing.Unit });
    });

    if (errors.length > 0) {
      return res.status(400).render('recipes/form', {
        title: 'Công thức: ' + item.ItemName,
        user: req.session.user,
        item,
        ingredients,
        lines: pickedIds
          .map((rawId, idx) => ({ ing: byId.get(String(rawId)), qty: pickedQtys[idx] }))
          .filter(x => x.ing)
          .map(x => ({
            IngredientID: x.ing.IngredientID,
            IngredientName: x.ing.IngredientName,
            Unit: x.ing.Unit,
            StockQuantity: x.ing.StockQuantity,
            MinStockLevel: x.ing.MinStockLevel,
            UnitCost: x.ing.UnitCost,
            QuantityRequired: x.qty,
          })),
        errors,
      });
    }

    await recipeModel.replaceRecipe(id, lines);
    req.flash('success', `Đã lưu công thức cho “${item.ItemName}” (${lines.length} nguyên liệu).`);
    return res.redirect('/recipes');
  } catch (err) {
    console.error('Recipe update error:', err);
    const [item, ingredients, lines] = await Promise.all([
      recipeModel.getById(id),
      recipeModel.getIngredients(),
      recipeModel.getRecipeLines(id),
    ]);
    return res.status(400).render('recipes/form', {
      title: 'Công thức',
      user: req.session.user,
      item,
      ingredients,
      lines,
      errors: ['Không lưu được công thức: ' + err.message],
    });
  }
}

module.exports = { index, show, update };
