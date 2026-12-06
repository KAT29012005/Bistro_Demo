// ============================================================
// config/db.config.js
// MySQL database connection pool
// ============================================================
const mysql = require('mysql2/promise');
require('dotenv').config();

const pool = mysql.createPool({
  host: process.env.DB_HOST || 'localhost',
  port: process.env.DB_PORT || 3306,
  user: process.env.DB_USER || 'sManager',
  password: process.env.DB_PASSWORD || 'Bistro@2026',
  database: process.env.DB_NAME || 'restaurant_cafe_db',
  waitForConnections: true,
  connectionLimit: 10,
  queueLimit: 0,
  charset: 'utf8mb4_unicode_ci',
  timezone: '+07:00',
});

// Test connection on startup
(async () => {
  try {
    const conn = await pool.getConnection();
    console.log('✅ MySQL connected to database:', process.env.DB_NAME || 'restaurant_cafe_db');
    conn.release();
  } catch (err) {
    console.error('❌ MySQL connection failed:', err.message);
    console.error('   Check .env file and make sure MySQL is running.');
  }
})();

module.exports = pool;
