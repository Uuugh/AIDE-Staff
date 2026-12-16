// Toolbar for the chat page: expand or collapse all messages, compact or comfortable spacing.
(function () {
  var main = document.querySelector('main');
  var msgs = Array.prototype.slice.call(document.querySelectorAll('.msg'));
  if (!main) return;
  var bar = document.createElement('div');
  bar.className = 'toolbar';
  function button(label, action) {
    var b = document.createElement('button');
    b.type = 'button';
    b.textContent = label;
    b.addEventListener('click', function () { action(b); });
    bar.appendChild(b);
    return b;
  }
  function setAll(closed) {
    msgs.forEach(function (m) { m.classList.toggle('closed', closed); });
  }
  button('Expand all', function () { setAll(false); });
  button('Collapse all', function () { setAll(true); });
  var tight = false;
  try { tight = localStorage.getItem('chat-tight') === '1'; } catch (e) {}
  function show(b) {
    document.body.classList.toggle('tight', tight);
    // The label names what a click does.
    b.textContent = tight ? 'Comfortable' : 'Compact';
  }
  show(button('Compact', function (b) {
    tight = !tight;
    try { localStorage.setItem('chat-tight', tight ? '1' : '0'); } catch (e) {}
    show(b);
  }));
  msgs.forEach(function (m) {
    var head = m.querySelector('.meta');
    if (head) head.addEventListener('click', function () { m.classList.toggle('closed'); });
  });
  main.insertBefore(bar, main.querySelector('header').nextSibling);
})();
