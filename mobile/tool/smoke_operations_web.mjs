import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

if (!process.argv[2]) throw new Error('Pass the path to the playwright-core package.');
const { chromium } = await import(pathToFileURL(resolve(process.argv[2], 'index.mjs')));
const app = 'http://127.0.0.1:5192';
const backend = 'http://127.0.0.1:5191';
const browser = await chromium.launch({ channel: 'chromium', headless: true });
try {
  const context = await browser.newContext({ serviceWorkers: 'block' });
  await context.route('**/*', route => {
    const origin = new URL(route.request().url()).origin;
    return origin === app || origin === backend ? route.continue() : route.abort();
  });
  async function login(id, path) {
    const isolated = id === 1 ? context : await browser.newContext({ serviceWorkers: 'block' });
    if (id !== 1) {
      await isolated.route('**/*', route => [app, backend].includes(new URL(route.request().url()).origin)
        ? route.continue() : route.abort());
    }
    const page = await isolated.newPage();
    await page.goto(app + '/login');
    await page.getByPlaceholder('Masukkan NIM').fill('fixture-' + id + '@example.invalid');
    await page.getByPlaceholder('Masukkan password').fill('synthetic-only-123');
    await page.getByRole('button', { name: 'Masuk', exact: true }).click();
    await page.waitForURL(app + path);
    return page;
  }

  const mentor = await login(1, '/beranda');
  await mentor.goto(app + '/anggota-saya');
  await mentor.getByText('Kandidat Flutter', { exact: true }).waitFor();
  await mentor.goto(app + '/tambah-anggota');
  await mentor.getByText('Kandidat Web', { exact: true }).waitFor();
  const patch = mentor.waitForResponse(response =>
    response.url().startsWith(backend + '/rest/v1/profiles') && response.request().method() === 'PATCH');
  await mentor.getByRole('button', { name: /Tambah/i }).click();
  if (!(await patch).ok()) throw new Error('Assignment did not succeed');
  await mentor.getByText('Anggota ditambahkan ke kelompok', { exact: true }).waitFor();
  await mentor.goto(app + '/anggota-saya');
  await mentor.getByText('Kandidat Web', { exact: true }).waitFor();
  await mentor.goto(app + '/dashboard/akun');
  await mentor.waitForURL(app + '/beranda');
  const operator = await login(3, '/dashboard');
  await operator.getByText('Sesi Fixture Bersama').first().waitFor();
  console.log('Web saw the Flutter assignment, claimed the second participant, and showed the shared active session.');
} finally {
  await browser.close();
}
