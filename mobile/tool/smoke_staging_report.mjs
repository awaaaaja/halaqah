import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { mkdtemp, readFile, readdir, rm, rmdir } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { createClient } from '@supabase/supabase-js';
import XLSX from 'xlsx';

const [cli, playwrightPackage, flutter, pdfPython] = process.argv.slice(2).filter(arg => !arg.startsWith('--'));
const verifyReport = !process.argv.includes('--realtime-auth-only');
const verifyAuthAndRealtime = !process.argv.includes('--reports-only');
if (!cli || verifyReport && (!playwrightPackage || !flutter || !pdfPython)) {
  throw new Error('Pass the Supabase CLI, playwright-core directory, Flutter and PDF Python paths.');
}
const ref = 'svuncbjrchcqjxelvgpp';
const url = 'https://' + ref + '.supabase.co';
const configText = await readFile('mobile/staging.local', 'utf8');
const config = configText.trim().startsWith('{') ? JSON.parse(configText) :
  Object.fromEntries(configText.split(/\r?\n/).filter(line => line.includes('='))
    .map(line => line.split(/=(.*)/s).slice(0, 2)));
const key = config.SUPABASE_PUBLISHABLE_KEY;
assert.ok(config.SUPABASE_URL === url && key?.startsWith('sb_publishable_'), 'Unexpected staging configuration');

const run = randomUUID();
const operator = randomUUID();
const members = Array.from({ length: 3 }, () => randomUUID());
const groups = [randomUUID(), randomUUID()];
const sessions = Array.from({ length: 3 }, () => randomUUID()).sort();
const address = (i) => 'qa-' + run + '-' + i + '@uji.staging.test';
const signupAddress = 'qa-' + run + '@example.com';
const password = randomUUID() + '!Qa2';
const day = '2099-07-17';
const output = await mkdtemp(join(tmpdir(), 'halaqah-staging-'));
const auth = { persistSession: false, autoRefreshToken: false };
let socket;
class TestTransport extends WebSocket {
  constructor(...args) {
    super(...args);
    socket = this;
  }
}
const client = createClient(url, key, {
  auth, realtime: { transport: TestTransport, reconnectAfterMs: () => 2500 },
});
const app = 'http://127.0.0.1:5193';
const sql = (body, readonly = false) => {
  try {
    return JSON.parse(execFileSync(cli, [
      'db', 'query', '--remote=' + ref, readonly ? '--read-only' : '--yes',
    ], { input: body, encoding: 'utf8', stdio: ['pipe', 'pipe', 'pipe'] })).rows;
  } catch {
    throw new Error('Staging SQL fixture operation failed.');
  }
};
const tick = () => new Promise(resolve => setTimeout(resolve, 125));
async function until(condition, description = 'staging smoke condition') {
  const deadline = Date.now() + 18000;
  while (!await condition()) {
    if (Date.now() >= deadline) throw Error('Timed out waiting for ' + description + '.');
    await tick();
  }
}
const fixtureUsers = [operator, ...members];
const literals = (ids) => ids.map(id => "'" + id + "'").join(',');
const reportCases = [
  ['all', '', '', 3, 3],
  ['group', groups[0], '', 2, 2],
  ['status', groups[0], 'izin', 1, 1],
  ['empty', groups[0], 'alpa', 0, 0],
];

let web, browser;
let fixtureStarted = false;
try {
  const fresh = sql("select count(*)::int as n from public.sessions where tanggal = '" + day + "';", true);
  assert.equal(fresh[0].n, 0, 'Test date is already occupied.');
  fixtureStarted = true;
  sql(`begin;
    insert into auth.users (instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,
      raw_app_meta_data,raw_user_meta_data,confirmation_token,recovery_token,email_change,email_change_token_new,created_at,updated_at)
    values ${fixtureUsers.map((id, i) =>
      `('00000000-0000-0000-0000-000000000000','${id}','authenticated','authenticated','${address(i)}',
      extensions.crypt('${password}', extensions.gen_salt('bf')),now(),
      '{"provider":"email","providers":["email"]}','{"nama":"QA Person ${i}","nim":"${run}-${i}"}','','','','',now(),now())`).join(',')};
    update public.profiles set role='super_admin',status_akun='aktif' where id='${operator}';
    insert into public.groups(id,nama_kelompok) values ('${groups[0]}','Grup QA A'),('${groups[1]}','Grup QA B');
    update public.profiles set status_akun='aktif', group_id=case when id='${members[2]}' then
      '${groups[1]}'::uuid else '${groups[0]}'::uuid end where id in (${literals(members)});
    insert into public.sessions(id,group_id,tanggal,judul_materi,created_by,is_open)
    values ('${sessions[0]}','${groups[0]}','${day}','Materi QA Live','${operator}',false),
      ('${sessions[1]}','${groups[0]}','${day}','Materi QA Empty','${operator}',false),
      ('${sessions[2]}','${groups[1]}','${day}','Materi QA Other','${operator}',false);
    insert into public.attendances(session_id,user_id,status,waktu_absen,scanned_by)
    values ('${sessions[0]}','${members[0]}','hadir','${day}T09:01:13Z','${operator}'),
      ('${sessions[0]}','${members[1]}','izin','${day}T09:02:23Z','${operator}'),
      ('${sessions[2]}','${members[2]}','alpa','${day}T09:03:33Z','${operator}');
    commit; select true as provisioned;`);
  const { error: loginError } = await client.auth.signInWithPassword({ email: address(0), password });
  assert.ok(!loginError, 'Synthetic operator login failed.');
  console.log('Authenticated synthetic operator in Supabase staging.');

  if (verifyReport) await compareReports();
  if (verifyAuthAndRealtime) {
    await probeSignup();
    await verifyReconnect();
  }
} finally {
  if (browser) await browser.close();
  if (web) web.kill();
  try {
    await client.removeAllChannels();
    if (fixtureStarted) {
      sql(`begin;
        delete from public.attendances where session_id in (${literals(sessions)});
        delete from public.sessions where id in (${literals(sessions)});
        update public.profiles set group_id=null where id in (${literals(fixtureUsers)});
        delete from public.groups where id in (${literals(groups)});
        delete from auth.users where id in (${literals(fixtureUsers)}) or email='${signupAddress}';
        commit; select true as cleaned;`);
      console.log('Staging fixture removed.');
    }
  } finally {
    for (const file of await readdir(output)) await rm(join(output, file));
    await rmdir(output);
  }
}

async function compareReports() {
  const { chromium } = await import(pathToFileURL(resolve(playwrightPackage, 'index.mjs')));
  const env = { ...process.env, VITE_SUPABASE_URL: url, VITE_SUPABASE_ANON_KEY: key };
  web = spawn(process.execPath, ['node_modules/vite/bin/vite.js', '--host', '127.0.0.1', '--port', '5193', '--strictPort'],
    { env, stdio: 'ignore' });
  await until(async () => (await fetch(app).catch(() => null))?.ok);
  browser = await chromium.launch({ channel: 'chromium', headless: true });
  const context = await browser.newContext({ serviceWorkers: 'block' });
  await context.route('**/*', route => {
    const request = new URL(route.request().url());
    if (request.origin === app || request.origin === url && request.pathname.startsWith('/auth/v1/')) {
      return route.continue();
    }
    if (request.origin !== url || !request.pathname.startsWith('/rest/v1/')) return route.abort();
    const table = request.pathname.split('/').at(-1);
    if (table === 'profiles' && request.searchParams.get('id') === 'eq.' + operator) return route.continue();
    if (table === 'groups') {
      request.searchParams.set('id', 'in.(' + groups.join(',') + ')');
      return route.continue({ url: request.href });
    }
    if (table === 'sessions') {
      const bounds = request.searchParams.getAll('tanggal');
      if (bounds.includes('gte.' + day) && bounds.includes('lte.' + day)) return route.continue();
    }
    if (table === 'attendances') {
      const filter = request.searchParams.get('session_id');
      if (filter?.startsWith('in.(') && filter.endsWith(')') &&
          filter.slice(4, -1).split(',').every(id => sessions.includes(id))) return route.continue();
    }
    return route.fulfill({ json: [] });
  });
  const page = await context.newPage();
  await page.goto(app + '/login');
  await page.getByPlaceholder('Masukkan NIM').fill(address(0));
  await page.getByPlaceholder('Masukkan password').fill(password);
  await page.getByRole('button', { name: 'Masuk', exact: true }).click();
  await page.waitForURL(app + '/dashboard');
  await page.goto(app + '/dashboard/laporan');
  const dates = page.locator('input[type=date]');
  for (const [mode, group, status, count, recorded] of reportCases) {
    await dates.nth(0).fill(day);
    await dates.nth(1).fill(day);
    await page.getByRole('combobox').nth(0).selectOption(group);
    await page.getByRole('combobox').nth(1).selectOption(status);
    const loaded = page.waitForResponse(response => response.url().includes('/rest/v1/sessions?') &&
      new URL(response.url()).searchParams.get('tanggal') === 'gte.' + day);
    await page.getByRole('button', { name: 'Cari', exact: true }).click();
    assert.ok((await loaded).ok());
    await until(async () => {
      const captions = await Promise.all(['Total Sesi', 'Total Absen'].map(label =>
        page.getByText(label, { exact: true }).locator('..').locator('p').first().textContent({ timeout: 1000 }).catch(() => '')));
      return captions[0] === String(count) && captions[1] === String(recorded);
    }, 'the report counts for ' + mode);
    if (!count) {
      await page.getByText('Tidak ada data untuk periode ini.').waitFor();
      assert.equal(await page.getByRole('button', { name: 'Export Excel', exact: true }).count(), 0);
      continue;
    }
    for (const [label, ext] of [['Export Excel', 'xlsx'], ['Export PDF', 'pdf']]) {
      const download = page.waitForEvent('download');
      await page.getByRole('button', { name: label, exact: true }).click();
      await (await download).saveAs(join(output, 'web-' + mode + '.' + ext));
    }
  }
  await browser.close();
  browser = null;
  console.log('Web staging report passed four date/group/status cases and exported XLSX and PDF.');

  const flutterEnv = { ...process.env, STAGING_OUTPUT: output, STAGING_URL: url, STAGING_KEY: key,
    STAGING_EMAIL: address(0), STAGING_PASSWORD: password, STAGING_REPORT_DAY: day, STAGING_GROUP: groups[0] };
  const args = ['test', 'test/staging_report_test.dart', '--reporter=expanded'];
  if (process.platform === 'win32') {
    execFileSync(process.env.ComSpec, ['/d', '/c', flutter, ...args], { cwd: 'mobile', env: flutterEnv, stdio: 'inherit' });
  } else {
    execFileSync(flutter, args, { cwd: 'mobile', env: flutterEnv, stdio: 'inherit' });
  }
  for (const [mode, , , count] of reportCases) {
    if (!count) continue;
    const books = await Promise.all(['web', 'flutter'].map(async source => {
      const bytes = await readFile(join(output, source + '-' + mode + '.xlsx'));
      const workbook = XLSX.read(bytes, { cellNF: true });
      const sheet = workbook.Sheets[workbook.SheetNames[0]];
      const rows = XLSX.utils.sheet_to_json(sheet, { header: 1, defval: '-' });
      for (const [index, row] of rows.slice(1).entries()) {
        if (row[7] === '-') continue;
        assert.ok(typeof row[7] === 'number' && XLSX.SSF.is_date(sheet['H' + (index + 2)].z),
          'Expected a date-typed time in XLSX.');
        row[7] = new Date(Date.UTC(1899, 11, 30) + Math.round(row[7] * 86400) * 1000)
          .toISOString().slice(0, 19).replace('T', ' ');
      }
      return rows;
    }));
    assert.deepEqual(books[0], books[1], 'XLSX cells differ for ' + mode);
    const expected = JSON.parse(await readFile(join(output, 'flutter-' + mode + '.json'), 'utf8'));
    assert.deepEqual(books[0].slice(1).map(row => row.slice(0, 7)), expected);
    for (const source of ['web', 'flutter']) {
      const pdf = join(output, source + '-' + mode + '.pdf');
      const contents = execFileSync(pdfPython, ['-c',
        'import sys; from pypdf import PdfReader; print(" ".join(p.extract_text() for p in PdfReader(sys.argv[1]).pages))',
        pdf], { encoding: 'utf8' }).replace(/\s+/g, ' ');
      const unwrapped = contents.replace(/\s/g, '');
      const rows = books[0].slice(1);
      for (const row of rows) {
        for (const [column, value] of row.entries()) {
          if (value === '-') continue;
          assert.ok(unwrapped.includes(value.replace(/\s/g, '')),
            source + ' PDF omitted fixture column ' + books[0][0][column] + ' in ' + mode);
        }
      }
      for (const column of [2, 5, 7]) {
        const expectedCounts = new Map();
        for (const row of rows) {
          if (row[column] === '-') continue;
          const token = row[column].replace(/\s/g, '');
          expectedCounts.set(token, (expectedCounts.get(token) ?? 0) + 1);
        }
        for (const [token, expectedCount] of expectedCounts) {
          assert.equal(unwrapped.split(token).length - 1, expectedCount,
            source + ' PDF row count differs for fixture column ' + books[0][0][column] + ' in ' + mode);
        }
      }
    }
  }
  console.log('Web/Flutter XLSX rows and typed times match; both PDFs contain the expected fixture data.');

}

async function probeSignup() {
  const settingsResponse = await fetch(url + '/auth/v1/settings', { headers: { apikey: key } });
  const settings = await settingsResponse.json();
  assert.ok(settingsResponse.ok && !settings.disable_signup && settings.mailer_autoconfirm === false);
  const probe = createClient(url, key, { auth: { ...auth, flowType: 'pkce' } });
  const { data: signup, error: signupError } = await probe.auth.signUp({
    email: signupAddress, password, options: {
      emailRedirectTo: 'id.halaqah.mobile.staging://auth-callback',
      data: { nama: 'QA Signup', nim: run + '-signup' },
    },
  });
  assert.ok(!signup?.session, 'Signup unexpectedly skipped email confirmation.');
  console.log('Signup response: ' + (signupError?.code ?? 'awaiting confirmation; synthetic inbox unavailable'));
}

async function verifyReconnect() {
  let subscribed = 0;
  const changes = [];
  client.channel('qa-' + run)
    .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'sessions', filter: 'id=eq.' + sessions[0] },
      event => changes.push(event.new.judul_materi))
    .subscribe(status => {
      if (status === 'SUBSCRIBED') subscribed++;
      console.log('Realtime channel: ' + status);
    });
  await until(() => subscribed >= 1, 'the first Realtime subscription');
  async function rename(title) {
    const { data, error } = await client.from('sessions').update({ judul_materi: title }).eq('id', sessions[0]).select('id');
    assert.ok(!error && data.length === 1, 'Synthetic Realtime mutation failed.');
  }
  await rename('QA Connected');
  await until(() => changes.includes('QA Connected'), 'the first session event');
  socket.close(4000, 'staging reconnect test');
  await until(() => !client.realtime.isConnected(), 'the WebSocket to close');
  await rename('QA Offline');
  await until(() => subscribed >= 2, 'the Realtime subscription to rejoin');
  const { data: snapshot } = await client.from('sessions').select('judul_materi').eq('id', sessions[0]).single();
  assert.equal(snapshot?.judul_materi, 'QA Offline');
  await rename('QA Reconnected');
  await until(() => changes.includes('QA Reconnected'), 'a post-reconnect session event');
  console.log('Realtime subscribed again after socket loss, recovered the offline state via snapshot, and delivered new events.');

}
