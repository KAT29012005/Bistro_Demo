# Bistro 03 Management System — Demo BTL2 (CO2013)

Hệ thống Quản lý Nhà hàng – Café (**Bistro 03**) xây dựng trên **MySQL 8.0** và **Node.js (Express + EJS)** theo kiến trúc **MVC**.

---

## 1. Yêu cầu hệ thống (Requirements)

- **MySQL Server:** phiên bản `8.0.16` trở lên *(bắt buộc để thực thi `CHECK` constraints)*.
- **Node.js:** phiên bản `18 LTS` trở lên *(khuyến nghị `20 LTS`)* và **npm** `9.x+`.
- **Trình duyệt web:** Chrome / Edge / Firefox phiên bản mới.

---

## 2. Cấu trúc thư mục

```text
demoDatabase2/
├── sql/        # Các script SQL (DDL, Triggers, Data, SP/Functions, Views, User sManager)
├── app/        # Mã nguồn ứng dụng web Node.js Express MVC
└── README.md   # File hướng dẫn này
```

---

## 3. Các bước cài đặt và chạy Demo

### Bước 1: Khởi tạo Cơ sở dữ liệu
Mở Terminal/CMD tại thư mục gốc `demoDatabase2/` và chạy lệnh sau bằng tài khoản `root` (DBA):

```bash
& "C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe" -u root -p --default-character-set=utf8mb4
SET NAMES utf8mb4;
source run_all.sql;
<<<<<<< HEAD
exit;
=======
>>>>>>> 33ce4dfc2aaf04fafdacaa11d44c8328a8c562a3
```

Lệnh này sẽ tự động tạo database `restaurant_cafe_db` gồm **24 bảng**, **11 triggers**, **318 dòng dữ liệu mẫu**, **4 functions**, **6 stored procedures**, **8 views**, đồng thời tạo user `sManager` (`Bistro@2026`) có toàn quyền trên database.

*(Tùy chọn)* Kiểm tra nhanh kết nối bằng user `sManager`:
```bash
mysql -u sManager -pBistro@2026 restaurant_cafe_db -e "SELECT COUNT(*) AS TotalMenuItems FROM MENU_ITEM;"
```

### Bước 2: Cài đặt thư viện và cấu hình môi trường
Di chuyển vào thư mục `app/`:

```bash
<<<<<<< HEAD
cd ..\app
=======
cd app
>>>>>>> 33ce4dfc2aaf04fafdacaa11d44c8328a8c562a3
npm install
```

Tạo file `.env` từ file mẫu *(nếu chưa có)*:
```bash
# macOS / Linux
cp .env.example .env

# Windows (CMD)
copy .env.example .env
```

Đảm bảo thông số kết nối trong `app/.env` khớp với MySQL trên máy:
```env
PORT=3000
DB_HOST=localhost
DB_PORT=3306
DB_USER=sManager
DB_PASSWORD=Bistro@2026
DB_NAME=restaurant_cafe_db
```

### Bước 3: Khởi chạy ứng dụng
```bash
# Chạy bình thường
npm start

# Hoặc chạy chế độ dev (tự động reload khi sửa code)
npm run dev
```

Khi terminal hiển thị `Server: http://localhost:3000`, mở trình duyệt và truy cập: **http://localhost:3000**

---

## 4. Hướng dẫn Test Demo

### Tài khoản đăng nhập
Tất cả tài khoản demo dùng chung mật khẩu: **`Bistro@2026`**

| Username | Vai trò | Mục đích test |
| :--- | :--- | :--- |
| `manager_an` | Manager | Truy cập đầy đủ Dashboard, Menu, Đơn hàng, Báo cáo |
| `cashier_binh` | Cashier | Test nghiệp vụ đơn hàng & thanh toán |
| `waiter_cuong` | Waiter | Test xem thực đơn & phục vụ |
| `waiter_khang` | Waiter *(Bị khóa)* | Test case báo lỗi tài khoản bị vô hiệu hóa (`IsActive = 0`) |

### Các chức năng chính cần kiểm thử
1. **Đăng nhập / Đăng xuất:** `/auth/login`, `/auth/logout` (kết nối DB bằng user `sManager`).
2. **Truy xuất, Lọc & Sắp xếp:** `/menu` — lọc theo danh mục, tìm theo tên/mã món, sắp xếp tăng/giảm, phân trang.
3. **CRUD & Màn hình ≥ 2 bảng:**
   - Thêm mới (`/menu/create`), sửa (`/menu/:id/edit`), xóa (có kiểm tra ràng buộc khóa ngoại).
   - Xem chi tiết món (`/menu/:id`) — hiển thị dữ liệu JOIN từ 4 bảng (`MENU_ITEM`, `CATEGORY`, `REQUIRES_INGREDIENT`/`INGREDIENT`, `ORDER_LINE`).
4. **Gọi Stored Procedures:**
   - Doanh thu theo tháng: `/reports/revenue` (`sp_calculate_monthly_revenue`)
   - Top món bán chạy: `/reports/top-items` (`sp_get_top_selling_items`)
   - Cảnh báo tồn kho thấp: `/reports/low-stock` (`sp_get_low_stock_ingredients`)

---

## 5. Xử lý lỗi thường gặp

- **`ECONNREFUSED 127.0.0.1:3306`**: Dịch vụ MySQL chưa được khởi động. Hãy bật MySQL Service rồi chạy lại.
- **`ER_ACCESS_DENIED_ERROR`**: Kiểm tra lại mật khẩu trong `app/.env` hoặc chạy lại `sql/04_create_user_smanager.sql` bằng quyền `root`.
- **Trùng port `3000`**: Đổi giá trị `PORT` trong `app/.env` (ví dụ `PORT=3001`) và khởi chạy lại.