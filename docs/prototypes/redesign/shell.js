// Theme switcher plus preview-only interactions shared by all four demos.
const root = document.documentElement;
const saved = localStorage.getItem('fluorine-theme');
if (saved) root.dataset.theme = saved;

for (const button of document.querySelectorAll('[data-set-theme]')) {
  button.setAttribute('aria-pressed', String((root.dataset.theme || 'kanagawa') === button.dataset.setTheme));
  button.addEventListener('click', () => {
    root.dataset.theme = button.dataset.setTheme;
    localStorage.setItem('fluorine-theme', button.dataset.setTheme);
    for (const b of document.querySelectorAll('[data-set-theme]')) b.setAttribute('aria-pressed', String(b === button));
  });
}

function toast(phone, text) {
  let el = phone.querySelector('.toast');
  if (!el) { el = document.createElement('div'); el.className = 'toast'; el.setAttribute('role', 'status'); phone.append(el); }
  el.textContent = text;
  el.classList.add('show');
  clearTimeout(el.timer);
  el.timer = setTimeout(() => el.classList.remove('show'), 1800);
}

// Answer buttons: [data-answer] inside [data-question]
document.addEventListener('click', (event) => {
  const answer = event.target.closest('[data-answer]');
  if (answer) {
    const q = answer.closest('[data-question]');
    q?.classList.add('answered');
    q?.querySelectorAll('[data-answer]').forEach((b) => (b.disabled = true));
    toast(answer.closest('.phone'), `Answered “${answer.dataset.answer}”. Preview only.`);
    return;
  }
  const filter = event.target.closest('[data-filter]');
  if (filter) {
    const phone = filter.closest('.phone');
    const on = filter.getAttribute('aria-pressed') !== 'true';
    phone.querySelectorAll('[data-filter]').forEach((b) => b.setAttribute('aria-pressed', 'false'));
    filter.setAttribute('aria-pressed', String(on));
    phone.querySelectorAll('[data-status]').forEach((row) => {
      row.hidden = on && row.dataset.status !== filter.dataset.filter;
    });
    phone.querySelectorAll('[data-group]').forEach((g) => {
      g.hidden = ![...g.querySelectorAll('[data-status]')].some((r) => !r.hidden);
    });
    return;
  }
  const mode = event.target.closest('[data-mode]');
  if (mode) {
    mode.parentElement.querySelectorAll('[data-mode]').forEach((b) => b.setAttribute('aria-pressed', String(b === mode)));
    return;
  }
  const act = event.target.closest('[data-toast]');
  if (act) toast(act.closest('.phone'), act.dataset.toast);
});

document.addEventListener('submit', (event) => {
  event.preventDefault();
  toast(event.target.closest('.phone'), 'Sent. Preview only.');
  event.target.reset();
});
