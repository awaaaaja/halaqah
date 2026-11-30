import assert from 'node:assert/strict';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

if (!process.argv[2]) throw new Error('Provide the path to a temporary playwright-core package.');
const { chromium } = await import(pathToFileURL(resolve(process.argv[2], 'index.mjs')));
const app = 'http://127.0.0.1:5189';
const backend = 'https://halaqah-fixture.example.invalid';
const member = { id: '10000000-0000-4000-8000-000000000001', nama: 'Anggota Uji', nim: 'UJI-A',
  email: 'member@example.invalid', role: 'user', status_akun: 'pending', group_id: null };
const operator = { id: '10000000-0000-4000-8000-000000000002', nama: 'Operator Uji',
  email: 'operator@example.invalid', role: 'super_admin', status_akun: 'aktif', group_id: null };
const registrant = { ...member, id: '10000000-0000-4000-8000-000000000003',
  email: 'ready@example.invalid', status_akun: 'pending' };
const profiles = [member, operator, registrant];
const browser = await chromium.launch({ channel: 'chromium', headless: true });
const errors = [];
let signupCalled = false;
let nimUsed = false;
let approved = false;

function makeSession(profile) {
  const expires = Math.floor(Date.now() / 1000) + 3600;
  const payload = Buffer.from(JSON.stringify({ sub: profile.id, exp: expires,
    role: 'authenticated' })).toString('base64url');
  return { access_token: 'eyJhbGciOiJIUzI1NiJ9.' + payload + '.fixture',
    refresh_token: 'synthetic-only', expires_in: 3600, expires_at: expires,
    token_type: 'bearer', user: { id: profile.id, email: profile.email,
      app_metadata: {}, user_metadata: {}, aud: 'authenticated' } };
}

async function pageForFixture() {
  const context = await browser.newContext({ serviceWorkers: 'block' });
  await context.route('**/*', async (route) => {
    const url = new URL(route.request().url());
    if (url.origin === app) return route.continue();
    if (url.origin !== backend) return route.abort();
    const headers = { 'access-control-allow-origin': app,
      'access-control-allow-methods': '*', 'access-control-allow-headers': '*' };
    const send = (json, extra = {}) => route.fulfill({ json, headers: { ...headers, ...extra } });
    if (route.request().method() === 'OPTIONS') return route.fulfill({ status: 204, headers });
    if (url.pathname.endsWith('/rpc/get_email_by_nim')) {
      nimUsed = route.request().postDataJSON().p_nim === member.nim;
      return send(member.email);
    }
    if (url.pathname.endsWith('/rpc/approve_user')) {
      approved = route.request().postDataJSON().new_status === 'aktif';
      if (approved) member.status_akun = 'aktif';
      return send(null);
    }
    if (url.pathname === '/auth/v1/token') {
      return send(makeSession(profiles.find(p => p.email === route.request().postDataJSON().email)));
    }
    if (url.pathname === '/auth/v1/signup') {
      signupCalled = true;
      const { email } = route.request().postDataJSON();
      return email === registrant.email
        ? send(makeSession(registrant))
        : send({ user: makeSession(member).user });
    }
    if (route.request().method() === 'HEAD') return route.fulfill({
      status: 200, headers: { ...headers, 'content-range': '0-0/1' },
    });
    if (url.pathname === '/rest/v1/profiles') {
      const id = url.searchParams.get('id')?.replace(/^eq\./, '');
      if (id) return send(profiles.filter(p => p.id === id));
      if (url.searchParams.get('status_akun') === 'eq.pending') {
        return send(profiles.filter(p => p.status_akun === 'pending' && (p !== registrant || signupCalled)));
      }
    }
    if (url.pathname.endsWith('/rpc/get_my_qr_token')) return send('synthetic-qr-payload');
    if (url.pathname === '/auth/v1/logout') return route.fulfill({ status: 204, headers });
    return send([]);
  });
  const page = await context.newPage();
  page.on('pageerror', error => errors.push(error.message));
  return page;
}

async function login(page, identifier) {
  await page.goto(app + '/login');
  await page.getByPlaceholder('Masukkan NIM').fill(identifier);
  await page.getByPlaceholder('Masukkan password').fill('fixture-only-123');
  await page.getByRole('button', { name: 'Masuk', exact: true }).click();
}

try {
  const guest = await pageForFixture();
  await guest.goto(app + '/dashboard');
  await guest.waitForURL('**/login');
  const participant = await pageForFixture();
  await login(participant, member.nim);
  await participant.waitForURL('**/pending');
  assert.equal(nimUsed, true);

  const admin = await pageForFixture();
  await login(admin, operator.email);
  await admin.waitForURL('**/dashboard');
  await admin.goto(app + '/dashboard/approval');
  await admin.getByRole('button', { name: 'Setujui', exact: true }).click();
  await admin.waitForFunction(() => ![...document.querySelectorAll('button')].some(button => button.textContent.trim() === 'Setujui'));
  assert.equal(approved, true);

  const active = await pageForFixture();
  await login(active, member.nim);
  await active.waitForURL('**/qr-saya');
  await active.goto(app + '/dashboard/approval');
  await active.waitForURL('**/qr-saya');
  console.log('PASS guest guard, email/NIM login, pending, approval, active and cross-role guard with HTTP fixtures.');

  async function submitSignup(email) {
    const register = await pageForFixture();
    await register.goto(app + '/register');
    const inputs = register.locator('form input');
    const fields = ['Pendaftar Uji', 'UJI-B', 'Program Uji', 'A', '2026',
      email, '', 'fixture-only-123', 'fixture-only-123'];
    for (const [i, value] of fields.entries()) await inputs.nth(i).fill(value);
    await register.getByRole('button', { name: 'Daftar', exact: true }).click();
    return register;
  }

  const confirmation = await submitSignup('new@example.invalid');
  await confirmation.getByText('Periksa email untuk konfirmasi akun sebelum masuk.').waitFor();
  assert.equal(signupCalled, true);
  const withSession = await submitSignup(registrant.email);
  await withSession.waitForURL('**/pending');
  console.log('PASS signup fixture supports both email confirmation and a pending session.');
  assert.deepEqual(errors, []);
} finally {
  await browser.close();
}
