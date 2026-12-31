// Dark or light, remembered on this computer. theme.js sets it before the page draws.
document.querySelector('[data-theme-toggle]')?.addEventListener('click', () => {
  const next = document.documentElement.dataset.theme === 'light' ? 'dark' : 'light';
  document.documentElement.dataset.theme = next;
  try { localStorage.setItem('theme', next); } catch (e) { /* Private browsing */ }
});

// Ask before anything that is hard to undo.
const dialog = document.querySelector('#confirm');
let waiting = null;
document.addEventListener('submit', (e) => {
  const form = e.target;
  if (form.dataset.confirm && form !== waiting) {
    e.preventDefault();
    waiting = form;
    dialog.querySelector('p').textContent = form.dataset.confirm;
    dialog.querySelector('[value=yes]').textContent = form.dataset.action || 'Continue';
    dialog.returnValue = '';
    dialog.showModal();
  }
});
dialog?.addEventListener('close', () => {
  const form = waiting;
  if (dialog.returnValue === 'yes') form.requestSubmit();
  waiting = null;
});

document.querySelectorAll('[data-copy]').forEach((button) => button.addEventListener('click', async () => {
  const from = document.querySelector(button.dataset.copy);
  try {
    await navigator.clipboard.writeText(from.textContent.trim());
    button.textContent = 'Copied';
  } catch (e) {
    getSelection().selectAllChildren(from);
    button.textContent = 'Press Ctrl+C';
  }
}));

document.querySelector('[data-menu]')?.addEventListener('click', (e) => {
  const open = document.body.classList.toggle('menu-open');
  e.currentTarget.setAttribute('aria-expanded', open);
});

// Bar chart: the day under the pointer or keyboard focus shows its figure.
document.querySelectorAll('.chart').forEach((chart) => {
  const out = chart.querySelector('output');
  const rest = out.textContent;
  chart.querySelectorAll('.slot').forEach((slot) => {
    const show = () => { out.textContent = slot.dataset.label; };
    ['pointerenter', 'focus'].forEach((n) => slot.addEventListener(n, show));
    ['pointerleave', 'blur'].forEach((n) => slot.addEventListener(n, () => { out.textContent = rest; }));
  });
});

// Choosing a role saves it.
document.querySelectorAll('select[data-submit]').forEach((s) => s.addEventListener('change', () => s.form.requestSubmit()));
