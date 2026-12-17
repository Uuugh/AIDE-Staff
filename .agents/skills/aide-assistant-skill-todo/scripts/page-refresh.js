// Refresh the to-do page when its content changes. todo.sh page copies this file
// next to the page, so scribe includes it in the to-do page only.
(function () {
  var KEY = 'aide-todo-refresh';
  var EVERY = 20000;
  var baseline = null;

  if (location.protocol === 'file:' || !window.fetch) return;

  // Keep the open and closed triangles and the scroll position across a reload.
  function restore() {
    var saved = null;
    try {
      saved = JSON.parse(sessionStorage.getItem(KEY) || 'null');
      sessionStorage.removeItem(KEY);
    } catch (e) {}
    if (!saved) return;
    var items = document.querySelectorAll('li.has-sub');
    if (saved.open && saved.open.length === items.length) {
      Array.prototype.forEach.call(items, function (li, i) {
        var collapsed = saved.open[i] === '0';
        li.classList.toggle('collapsed', collapsed);
        var t = li.querySelector(':scope > .tri');
        if (t) t.setAttribute('aria-expanded', String(!collapsed));
      });
    }
    if (typeof saved.y === 'number') window.scrollTo(0, saved.y);
  }

  function state() {
    return Array.prototype.map.call(document.querySelectorAll('li.has-sub'), function (li) {
      return li.classList.contains('collapsed') ? '0' : '1';
    }).join('');
  }

  // The text of the body only: the triangles and the theme button do not count.
  function textOf(html) {
    var doc = new DOMParser().parseFromString(html, 'text/html');
    return doc.body ? doc.body.textContent : '';
  }

  function check() {
    try {
      fetch(location.href, { cache: 'no-store' })
        .then(function (r) { return r.ok ? r.text() : null; })
        .then(function (html) {
          if (typeof html !== 'string') return;
          var text = textOf(html);
          if (baseline === null) { baseline = text; return; }
          if (text === baseline) return;
          try {
            sessionStorage.setItem(KEY, JSON.stringify({ open: state(), y: window.scrollY }));
          } catch (e) {}
          location.reload();
        })
        .catch(function () {});
    } catch (e) {}
  }

  restore();
  check();
  setInterval(check, EVERY);
})();
