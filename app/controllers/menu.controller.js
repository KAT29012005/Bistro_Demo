// ============================================================
// controllers/menu.controller.js
// CRUD MENU_ITEM - Phần 3.3 (1đ CRUD + 0.3đ màn hình ≥2 bảng)
// ============================================================
const menuModel = require('../models/menu_item.model');

// GET /menu - danh sách món với filter + sort + pagination
async function index(req, res) {
  try {
    const filters = {
      category_id: req.query.category_id || null,
      name_search: req.query.name_search || null,
      sort_by: req.query.sort_by || 'ItemName',
      sort_order: req.query.sort_order === 'desc' ? 'desc' : 'asc',
      page: parseInt(req.query.page) || 1,
      limit: 10,
    };
    const { items, total, page, totalPages } = await menuModel.getAll(filters);
    const categories = await menuModel.getAllCategories();

    res.render('menu/list', {
      title: 'Danh sách món ăn',
      user: req.session.user,
      items,
      categories,
      filters,
      pagination: { total, page, totalPages, limit: filters.limit },
      query: req.query,
    });
  } catch (err) {
    console.error('Menu index error:', err);
    res.status(500).render('errors/500', {
      title: 'Lỗi',
      user: req.session.user,
      error: { message: err.message },
    });
  }
}

// GET /menu/create - form tạo món
async function showCreateForm(req, res) {
  try {
    const categories = await menuModel.getAllCategories();
    res.render('menu/form', {
      title: 'Thêm món mới',
      user: req.session.user,
      item: { ItemName: '', Description: '', Note: '', Price: '', Cost: '', Status: 'Available', ImageURL: '', CategoryID: '' },
      categories,
      tags: [],
      action: '/menu/create',
      method: 'POST',
      errors: null,
    });
  } catch (err) {
    console.error('Show create form error:', err);
    res.redirect('/menu');
  }
}

// POST /menu/create - xử lý tạo món
async function create(req, res) {
  const { CategoryID, ItemName, Description, Note, Price, Cost, Status, ImageURL, Tags } = req.body;

  // Validate input - Phần 3.3: kiểm tra hợp lệ + thông báo lỗi rõ
  const errors = [];
  if (!ItemName || ItemName.trim().length < 2) {
    errors.push('Tên món phải có ít nhất 2 ký tự');
  }
  if (!CategoryID) {
    errors.push('Vui lòng chọn danh mục');
  }
  const priceNum = parseFloat(Price);
  if (isNaN(priceNum) || priceNum <= 0) {
    errors.push('Giá phải là số dương');
  } else if (priceNum > 5000000) {
    errors.push('Giá không được vượt 5.000.000đ');
  }
  const costNum = parseFloat(Cost || 0);
  if (isNaN(costNum) || costNum < 0) {
    errors.push('Giá vốn phải là số không âm');
  } else if (costNum > priceNum) {
    errors.push('Giá vốn không được vượt giá bán');
  }
  if (!['Available', 'Unavailable'].includes(Status)) {
    errors.push('Trạng thái không hợp lệ');
  }

  if (errors.length > 0) {
    const categories = await menuModel.getAllCategories();
    return res.render('menu/form', {
      title: 'Thêm món mới',
      user: req.session.user,
      item: req.body,
      categories,
      tags: Tags ? (Array.isArray(Tags) ? Tags : [Tags]) : [],
      action: '/menu/create',
      method: 'POST',
      errors,
    });
  }

  try {
    const itemId = await menuModel.create({
      CategoryID, ItemName, Description, Note, Price: priceNum,
      Cost: costNum, Status, ImageURL,
    });
    // Cập nhật tags (nếu có)
    if (Tags) {
      const tagArray = Array.isArray(Tags) ? Tags : [Tags];
      await menuModel.updateTags(itemId, tagArray.filter(t => t && t.trim()));
    }
    res.redirect('/menu/' + itemId);
  } catch (err) {
    console.error('Create menu error:', err);
    const categories = await menuModel.getAllCategories();
    res.render('menu/form', {
      title: 'Thêm món mới',
      user: req.session.user,
      item: req.body,
      categories,
      tags: Tags ? (Array.isArray(Tags) ? Tags : [Tags]) : [],
      action: '/menu/create',
      method: 'POST',
      errors: [err.message],
    });
  }
}

// GET /menu/:id - chi tiết món (màn hình ≥2 bảng: MENU_ITEM + CATEGORY + INGREDIENT)
async function show(req, res) {
  try {
    const id = parseInt(req.params.id);
    const item = await menuModel.getById(id);
    if (!item) {
      return res.status(404).render('errors/404', {
        title: 'Không tìm thấy',
        user: req.session.user,
        url: req.url,
      });
    }
    res.render('menu/detail', {
      title: item.ItemName,
      user: req.session.user,
      item,
    });
  } catch (err) {
    console.error('Show menu error:', err);
    res.status(500).render('errors/500', {
      title: 'Lỗi',
      user: req.session.user,
      error: { message: err.message },
    });
  }
}

// GET /menu/:id/edit - form sửa món
async function showEditForm(req, res) {
  try {
    const id = parseInt(req.params.id);
    const item = await menuModel.getById(id);
    if (!item) {
      return res.redirect('/menu');
    }
    const categories = await menuModel.getAllCategories();
    res.render('menu/form', {
      title: 'Sửa món: ' + item.ItemName,
      user: req.session.user,
      item,
      categories,
      tags: item.Tags || [],
      action: '/menu/' + id + '/edit?_method=PUT',
      method: 'POST',
      errors: null,
    });
  } catch (err) {
    console.error('Show edit form error:', err);
    res.redirect('/menu');
  }
}

// PUT /menu/:id - xử lý cập nhật món
async function update(req, res) {
  const id = parseInt(req.params.id);
  const { CategoryID, ItemName, Description, Note, Price, Cost, Status, ImageURL, Tags } = req.body;

  // Validate input
  const errors = [];
  if (!ItemName || ItemName.trim().length < 2) errors.push('Tên món phải có ít nhất 2 ký tự');
  if (!CategoryID) errors.push('Vui lòng chọn danh mục');
  const priceNum = parseFloat(Price);
  if (isNaN(priceNum) || priceNum <= 0) errors.push('Giá phải là số dương');
  const costNum = parseFloat(Cost || 0);
  if (isNaN(costNum) || costNum < 0) errors.push('Giá vốn phải là số không âm');
  else if (costNum > priceNum) errors.push('Giá vốn không được vượt giá bán');

  if (errors.length > 0) {
    const categories = await menuModel.getAllCategories();
    return res.render('menu/form', {
      title: 'Sửa món',
      user: req.session.user,
      item: { ...req.body, ItemID: id },
      categories,
      tags: Tags ? (Array.isArray(Tags) ? Tags : [Tags]) : [],
      action: '/menu/' + id + '/edit?_method=PUT',
      method: 'POST',
      errors,
    });
  }

  try {
    const ok = await menuModel.update(id, {
      CategoryID, ItemName, Description, Note,
      Price: priceNum, Cost: costNum, Status, ImageURL,
    });
    if (Tags) {
      const tagArray = Array.isArray(Tags) ? Tags : [Tags];
      await menuModel.updateTags(id, tagArray.filter(t => t && t.trim()));
    }
    res.redirect('/menu/' + id);
  } catch (err) {
    console.error('Update menu error:', err);
    const categories = await menuModel.getAllCategories();
    res.render('menu/form', {
      title: 'Sửa món',
      user: req.session.user,
      item: { ...req.body, ItemID: id },
      categories,
      tags: Tags ? (Array.isArray(Tags) ? Tags : [Tags]) : [],
      action: '/menu/' + id + '/edit?_method=PUT',
      method: 'POST',
      errors: [err.message],
    });
  }
}

// DELETE /menu/:id - xóa món
async function remove(req, res) {
  try {
    const id = parseInt(req.params.id);
    await menuModel.remove(id);
    res.redirect('/menu');
  } catch (err) {
    console.error('Delete menu error:', err);
    // Render lại list với error
    const filters = { page: 1, limit: 10, sort_by: 'ItemName', sort_order: 'asc' };
    const { items, total, page, totalPages } = await menuModel.getAll(filters);
    const categories = await menuModel.getAllCategories();
    res.render('menu/list', {
      title: 'Danh sách món ăn',
      user: req.session.user,
      items, categories,
      filters,
      pagination: { total, page, totalPages, limit: 10 },
      query: {},
      error: err.message,
    });
  }
}

module.exports = { index, showCreateForm, create, show, showEditForm, update, remove };
