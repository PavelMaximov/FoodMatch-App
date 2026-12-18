'use strict';

const form = document.querySelector('#delete-account-form');
const status = document.querySelector('#status');
const submit = form.querySelector('button');
const configuredOrigin = document.querySelector('meta[name="foodmatch-api-origin"]').content;
const api = new URL('/api/auth/delete-account', configuredOrigin || location.origin);
const isLocal = ['localhost', '127.0.0.1'].includes(location.hostname);

if ((location.protocol !== 'https:' || api.protocol !== 'https:') &&
    !(isLocal && api.origin === location.origin)) {
  status.textContent = 'Open this page over HTTPS to delete your account.';
} else {
  form.hidden = false;
  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    if (submit.disabled) return;
    const { email, password } = Object.fromEntries(new FormData(form));
    submit.disabled = true;
    status.textContent = 'Deleting your account…';
    try {
      const response = await fetch(api, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ email, password }),
        credentials: 'omit',
        redirect: 'error',
        cache: 'no-store',
      });
      if (response.ok && (await response.json()).success === true) {
        form.reset();
        form.hidden = true;
        status.textContent = 'Your FoodMatch account was deleted.';
      } else if (response.status === 400) {
        status.textContent = 'Check your email and password and try again.';
      } else if (response.status === 429) {
        status.textContent = 'Too many attempts. Please wait a bit and try again.';
      } else {
        status.textContent = 'We could not confirm the deletion. Please try again.';
      }
    } catch {
      status.textContent = 'We could not confirm the deletion. Please try again.';
    } finally {
      form.elements.password.value = '';
      submit.disabled = false;
    }
  });
}
