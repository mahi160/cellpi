for (const actions of document.querySelectorAll('.actions')) {
  actions.addEventListener('click', (event) => {
    if (!(event.target instanceof HTMLButtonElement)) return;
    actions.nextElementSibling.textContent = `${event.target.dataset.answer} in this preview. Nothing was sent to Pi.`;
    for (const button of actions.querySelectorAll('button')) button.disabled = true;
  });
}

const switches = document.querySelectorAll('[data-thread]');
for (const current of switches) {
  current.addEventListener('click', () => {
    for (const button of switches) {
      const selected = button === current;
      button.setAttribute('aria-pressed', String(selected));
      document.getElementById(`thread-${button.dataset.thread}`).hidden = !selected;
    }
  });
}

for (const form of document.querySelectorAll('.composer')) {
  form.addEventListener('submit', (event) => {
    event.preventDefault();
    form.querySelector('[role="status"]').textContent = 'Preview only. No message was sent to Pi.';
    form.reset();
  });
}
