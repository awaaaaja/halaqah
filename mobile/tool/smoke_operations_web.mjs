import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import XLSX from 'xlsx';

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

  const day = new Date().toISOString().slice(0, 10);
  const groupId = '20000000-0000-4000-8000-000000000011';
  const sessions = [1, 2].map((id) => ({
    id: '30000000-0000-4000-8000-00000000000' + id,
    tanggal: day, group_id: groupId, judul_materi: 'Materi fixture ' + id,
    groups: { nama_kelompok: 'Grup laporan fixture' }, profiles: { nama: 'Murabbi fixture' },
  }));
  const checkIns = Array.from({ length: 999 }, (_, i) => ({
    session_id: sessions[0].id, user_id: 'fixture-' + i,
    status: i % 2 ? 'hadir' : 'izin', waktu_absen: day + 'T09:00:00Z',
    profiles: { nama: 'Peserta laporan ' + i, nim: String(i + 1).padStart(5, '0') },
  }));
  const offsets = [];
  await operator.route(/\/rest\/v1\/(?:sessions|attendances)\?/, async (route) => {
    const url = new URL(route.request().url());
    const isAttendance = url.pathname.endsWith('/attendances');
    const start = Number(url.searchParams.get('offset') || 0);
    const limit = Number(url.searchParams.get('limit') || 200);
    if (isAttendance) offsets.push(start);
    const rows = isAttendance ? checkIns : sessions;
    await route.fulfill({ json: rows.slice(start, start + limit) });
  });
  await operator.goto(app + '/dashboard/laporan');
  await operator.getByText('Lihat anggota (999)', { exact: true }).waitFor();
  await operator.getByText('Lihat anggota (0)', { exact: true }).waitFor();
  assert.deepEqual(offsets, [0, 200, 400, 600, 800]);

  const download = async (name) => {
    const event = operator.waitForEvent('download');
    await operator.getByRole('button', { name, exact: true }).click();
    return readFile(await (await event).path());
  };
  const excel = XLSX.read(await download('Export Excel'), { cellDates: true });
  const rows = XLSX.utils.sheet_to_json(excel.Sheets['Laporan Absensi']);
  assert.equal(rows.length, 1000);
  assert.equal(rows[0].NIM, '00001');
  assert.ok(rows[0].Waktu instanceof Date);
  assert.equal(rows.at(-1).Status, '-');
  const pdf = await download('Export PDF');
  assert.equal(pdf.subarray(0, 5).toString(), '%PDF-');
  assert.match(pdf.toString('latin1'), /\/Count \d{2}/);
  console.log('Web report paginated and exported 999 attendance rows plus one empty session to XLSX and PDF.');

  const member = await login(4, '/qr-saya');
  const participant = '10000000-0000-4000-8000-000000000004';
  await member.route('**/rest/v1/asa_settings?*', route => route.fulfill({
    json: [{ id: 'synthetic-period', periode: 'ASA-FIXTURE', tahun: 2026, is_active: true }],
  }));
  await member.route('**/rest/v1/penilaian_user_view?*', route => {
    const url = new URL(route.request().url());
    assert.equal(url.searchParams.get('user_id'), 'eq.' + participant);
    assert.equal(url.searchParams.get('select'), 'user_id,periode,kehadiran,amalan_yaumi');
    return route.fulfill({ json: [{ user_id: participant, periode: 'ASA-FIXTURE', kehadiran: 50, amalan_yaumi: 85 }] });
  });
  await member.goto(app + '/riwayat-penilaian');
  await member.getByText('50%', { exact: true }).waitFor();
  await member.getByText('85%', { exact: true }).waitFor();

  const logChanges = [];
  await member.route('**/rest/v1/daily_worship_logs?*', async (route) => {
    if (route.request().method() === 'GET') return route.fulfill({ json: [] });
    const snapshot = route.request().postDataJSON();
    logChanges.push(snapshot);
    return route.fulfill({ json: { id: 'log-fixture', updated_at: day + 'T09:00:00Z', ...snapshot } });
  });
  await member.goto(app + '/amalan?tanggal=2026-06-16');
  const previousDay = member.waitForResponse(response =>
    response.url().includes('/daily_worship_logs?') && new URL(response.url()).searchParams.get('tanggal') === 'eq.2026-06-15');
  await member.getByRole('combobox').first().selectOption('tepat_waktu');
  await member.getByRole('button', { name: 'Hari sebelumnya' }).click();
  await previousDay;
  assert.equal(logChanges.length, 1);
  assert.equal(logChanges[0].tanggal, '2026-06-16');
  assert.equal(logChanges[0].user_id, participant);
  assert.equal(logChanges[0].shalat_subuh, 'tepat_waktu');
  console.log('Web loaded the member-only ASA projection and flushed a pending worship edit to its original day.');
} finally {
  await browser.close();
}
