// Shared page script: included by scribe.sh for every kind, before the kind script.
(function () {
  var root = document.documentElement;

  // 1. Collapsible items: a triangle for each list item that has a nested list.
  // Checked: collapsed. Unchecked: open. Print shows all (CSS).
  Array.prototype.forEach.call(document.querySelectorAll('li'), function (li) {
    var sub = Array.prototype.find.call(li.children, function (c) {
      return c.tagName === 'UL' || c.tagName === 'OL';
    });
    if (!sub) return;
    var box = Array.prototype.find.call(li.querySelectorAll('input[type=checkbox]'), function (cb) {
      return cb.closest('li') === li;
    });
    // No checkbox: open a branch that has sub-branches, fold a plain list of items.
    var open = box ? !box.checked : !!sub.querySelector(':scope > li > ul, :scope > li > ol');
    var btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'tri';
    btn.textContent = '▸';
    btn.setAttribute('aria-label', 'Show or hide the nested items');
    btn.setAttribute('aria-expanded', String(open));
    li.insertBefore(btn, li.firstChild);
    li.classList.add('has-sub');
    if (!open) li.classList.add('collapsed');
    btn.addEventListener('click', function () {
      var nowCollapsed = li.classList.toggle('collapsed');
      btn.setAttribute('aria-expanded', String(!nowCollapsed));
    });
  });

  // Current items: a task whose own text holds the mark \u25B6 is highlighted and its parents open.
  Array.prototype.forEach.call(document.querySelectorAll('li'), function (li) {
    var own = li.querySelector(':scope > label, :scope > p > label');
    if (!own || own.textContent.indexOf('\u25B6') === -1) return;
    li.classList.add('current');
    for (var up = li.parentElement && li.parentElement.closest('li'); up; up = up.parentElement.closest('li')) {
      up.classList.remove('collapsed');
      var t = up.querySelector(':scope > .tri');
      if (t) t.setAttribute('aria-expanded', 'true');
    }
  });

  // 2. Light/dark button at the top of every page. Default: the system setting.
  var KEY = 'aide-theme';
  var saved = null;
  try { saved = localStorage.getItem(KEY); } catch (e) {}
  var dark = saved ? saved === 'dark'
    : !!(window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches);
  var theme = document.createElement('button');
  theme.type = 'button';
  theme.className = 'theme';
  function apply() {
    root.setAttribute('data-theme', dark ? 'dark' : 'light');
    theme.textContent = dark ? 'Light mode' : 'Dark mode';
    theme.setAttribute('aria-pressed', String(dark));
  }
  theme.addEventListener('click', function () {
    dark = !dark;
    try { localStorage.setItem(KEY, dark ? 'dark' : 'light'); } catch (e) {}
    apply();
  });
  var host = document.querySelector('header') || document.body;
  host.insertBefore(theme, host.firstChild);
  apply();
})();
