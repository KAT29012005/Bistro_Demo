// ============================================================
// main.js - Hành vi giao diện dùng chung (Bistro 03)
// Không phụ thuộc jQuery; chỉ dùng Bootstrap bundle cho dropdown.
// ============================================================
(function () {
  'use strict';

  /* ---------- Theme (dark / light) ---------- */
  var THEME_KEY = 'bistro03-theme';

  function applyTheme(theme) {
    document.documentElement.setAttribute('data-theme', theme);
    document.querySelectorAll('[data-theme-toggle]').forEach(function (btn) {
      var isDark = theme === 'dark';
      btn.setAttribute('aria-pressed', isDark ? 'true' : 'false');
      btn.setAttribute('title', isDark ? 'Chuyển sang chế độ sáng' : 'Chuyển sang chế độ tối');
    });
  }

  function currentTheme() {
    return document.documentElement.getAttribute('data-theme') === 'dark' ? 'dark' : 'light';
  }

  try {
    var savedTheme = window.localStorage.getItem(THEME_KEY);
    var prefersDark = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;
    applyTheme(savedTheme || (prefersDark ? 'dark' : 'light'));
  } catch (err) {
    applyTheme('light');
  }

  function initTheme() {
    document.querySelectorAll('[data-theme-toggle]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var next = currentTheme() === 'dark' ? 'light' : 'dark';
        applyTheme(next);
        try { window.localStorage.setItem(THEME_KEY, next); } catch (err) { /* ignore */ }
      });
    });
    applyTheme(currentTheme());
  }

  /* ---------- Chuyển trang mềm ---------- */
  function initPageTransitions() {
    document.addEventListener('click', function (event) {
      if (event.defaultPrevented || event.button !== 0) return;
      if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
      var link = event.target.closest('a[href]');
      if (!link) return;
      if (link.target || link.hasAttribute('download') || link.hasAttribute('data-no-transition')) return;
      var href = link.getAttribute('href');
      if (!href || href.charAt(0) === '#' || /^(mailto|tel|javascript):/i.test(href)) return;
      var url;
      try { url = new URL(link.href, window.location.href); } catch (err) { return; }
      if (url.origin !== window.location.origin) return;
      if (url.pathname === window.location.pathname && url.search === window.location.search) return;
      event.preventDefault();
      document.body.classList.add('is-leaving');
      window.setTimeout(function () { window.location.href = url.href; }, 160);
    });

    window.addEventListener('pageshow', function () {
      document.body.classList.remove('is-leaving');
    });
  }

  /* ---------- Sidebar off-canvas (mobile) ---------- */
  function initSidebar() {
    var sidebar = document.getElementById('sidebarMenu');
    var toggle = document.querySelector('[data-sidebar-toggle]');
    if (!sidebar || !toggle) return;

    var overlay = document.querySelector('.side-overlay');
    if (!overlay) {
      overlay = document.createElement('div');
      overlay.className = 'side-overlay';
      document.body.appendChild(overlay);
    }

    function setOpen(open) {
      sidebar.classList.toggle('is-open', open);
      overlay.classList.toggle('is-visible', open);
      toggle.setAttribute('aria-expanded', open ? 'true' : 'false');
      document.body.style.overflow = open ? 'hidden' : '';
      if (open) {
        var firstLink = sidebar.querySelector('.side-link');
        if (firstLink) firstLink.focus({ preventScroll: true });
      }
    }

    toggle.addEventListener('click', function () {
      setOpen(!sidebar.classList.contains('is-open'));
    });

    overlay.addEventListener('click', function () {
      setOpen(false);
      toggle.focus({ preventScroll: true });
    });

    document.addEventListener('keydown', function (event) {
      if (event.key === 'Escape' && sidebar.classList.contains('is-open')) {
        setOpen(false);
        toggle.focus({ preventScroll: true });
      }
    });

    // Đóng khi chọn một mục điều hướng trên mobile
    sidebar.querySelectorAll('.side-link').forEach(function (link) {
      link.addEventListener('click', function () {
        if (window.matchMedia('(max-width: 991.98px)').matches) setOpen(false);
      });
    });

    // Trở về trạng thái desktop khi resize
    window.addEventListener('resize', function () {
      if (!window.matchMedia('(max-width: 991.98px)').matches) {
        sidebar.classList.remove('is-open');
        overlay.classList.remove('is-visible');
        document.body.style.overflow = '';
        toggle.setAttribute('aria-expanded', 'false');
      }
    });
  }

  /* ---------- Xác nhận trước hành động phá huỷ ---------- */
  function initConfirm() {
    document.querySelectorAll('form[data-confirm]').forEach(function (form) {
      form.addEventListener('submit', function (event) {
        var message = form.getAttribute('data-confirm') || 'Bạn có chắc muốn thực hiện hành động này?';
        if (!window.confirm(message)) event.preventDefault();
      });
    });
  }

  /* ---------- Tự ẩn thông báo ---------- */
  function initFlash() {
    document.querySelectorAll('[data-flash]').forEach(function (box) {
      var closeBtn = box.querySelector('.alert-close');
      if (closeBtn) {
        closeBtn.addEventListener('click', function () {
          box.remove();
        });
      }
      window.setTimeout(function () {
        box.style.transition = 'opacity 240ms ease, transform 240ms ease, margin 240ms ease';
        box.style.opacity = '0';
        box.style.transform = 'translateY(-6px)';
        window.setTimeout(function () { box.remove(); }, 260);
      }, 7000);
    });
  }

  /* ---------- Nút submit: chặn double-submit ---------- */
  function initSubmitGuard() {
    document.querySelectorAll('form[data-guard]').forEach(function (form) {
      form.addEventListener('submit', function () {
        var button = form.querySelector('button[type="submit"]');
        if (!button || button.disabled) return;
        window.setTimeout(function () {
          button.disabled = true;
          button.dataset.originalLabel = button.innerHTML;
          button.innerHTML = '<i class="fa-solid fa-circle-notch fa-spin" aria-hidden="true"></i> Đang lưu…';
        }, 10);
      });
    });
  }

  document.addEventListener('DOMContentLoaded', function () {
    initTheme();
    initSidebar();
    initConfirm();
    initFlash();
    initSubmitGuard();
    initPageTransitions();
  });
})();
