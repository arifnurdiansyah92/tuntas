// Reveal and copy buttons of masked secrets in the super admin (markup: super_admin/application/_secret_value).
// The buttons are direct children of the field, which holds the value in data-secret-text.
// Function declarations only: this classic script must tolerate being included more than once.
function maskSecret(field) {
  const text = field.querySelector('[data-secret-masked]');
  if (!text) return;
  text.textContent = '•'.repeat(field.dataset.secretText?.length || 10);
  text.dataset.secretMasked = 'true';
}

// navigator.clipboard only exists in secure contexts; a self-hosted console on plain HTTP falls back to execCommand.
function writeClipboard(text) {
  if (navigator.clipboard && window.isSecureContext) {
    return navigator.clipboard.writeText(text);
  }
  return new Promise((resolve, reject) => {
    const area = document.createElement('textarea');
    area.value = text;
    area.setAttribute('readonly', '');
    area.className = 'fixed left-0 top-0 opacity-0';
    document.body.appendChild(area);
    area.select();
    const copied = document.execCommand('copy');
    area.remove();
    if (copied) resolve();
    else reject(new Error('copy failed'));
  });
}

function showSecretIcon(button, name) {
  button.querySelectorAll('[data-secret-icon]').forEach(icon => {
    icon.classList.toggle('hidden', icon.dataset.secretIcon !== name);
  });
}

// eslint-disable-next-line no-unused-vars
function toggleSecretField(e) {
  e.preventDefault();
  e.stopPropagation();

  const toggler = e.currentTarget;
  const secretField = toggler.parentElement;
  const textElement = secretField.querySelector('[data-secret-masked]');
  if (!textElement) return;

  const reveal = textElement.dataset.secretMasked === 'true';
  if (reveal) {
    textElement.textContent = secretField.dataset.secretText;
    textElement.dataset.secretMasked = 'false';
  } else {
    maskSecret(secretField);
  }
  showSecretIcon(toggler, reveal ? 'hide' : 'show');
  toggler.setAttribute('aria-pressed', String(reveal));
  const label = reveal ? toggler.dataset.labelHide : toggler.dataset.labelShow;
  if (label) {
    toggler.setAttribute('aria-label', label);
    toggler.setAttribute('title', label);
  }
}

// eslint-disable-next-line no-unused-vars
function copySecretField(e) {
  e.preventDefault();
  e.stopPropagation();

  const copier = e.currentTarget;
  const secretField = copier.parentElement;
  const status = secretField.querySelector('[data-secret-status]');

  writeClipboard(secretField.dataset.secretText).then(() => {
    showSecretIcon(copier, 'copied');
    if (status) status.textContent = copier.dataset.labelCopied || '';
    setTimeout(() => {
      showSecretIcon(copier, 'copy');
      if (status) status.textContent = '';
    }, 2000);
  });
}

document.addEventListener('DOMContentLoaded', () => {
  document.querySelectorAll('.cell-data__secret-field').forEach(maskSecret);
});
