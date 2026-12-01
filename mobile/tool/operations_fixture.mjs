import { createServer } from 'node:http';

const group = { id: '20000000-0000-4000-8000-000000000001', nama_kelompok: 'Kelompok Uji Operasional' };
const account = (id, nama, role, group_id, status_akun = 'aktif') => ({
  id: '10000000-0000-4000-8000-' + String(id).padStart(12, '0'), nama, role, group_id, status_akun,
  email: 'fixture-' + id + '@example.invalid', nim: 'UJI-' + id,
});
const mentor = account(1, 'Mentor Fixture', 'admin', group.id);
const peer = account(2, 'Mentor Kedua', 'admin', group.id);
const operator = account(3, 'Operator Fixture', 'super_admin', null);
const forFlutter = account(4, 'Kandidat Flutter', 'user', null);
const forWeb = account(5, 'Kandidat Web', 'user', null);
const inactive = account(6, 'Murabbi Nonaktif', 'admin', group.id, 'nonaktif');
const noGroup = account(7, 'Murabbi Tanpa Grup', 'admin', null);
const swapGroup = { id: '20000000-0000-4000-8000-000000000002', nama_kelompok: 'Kelompok Rotasi' };
const emptyGroup = { id: '20000000-0000-4000-8000-000000000003', nama_kelompok: 'Kelompok Kosong' };
const oldMentor = account(8, 'Mentor Lama', 'admin', swapGroup.id);
const replacement = account(9, 'Mentor Pengganti', 'admin', null);
swapGroup.murabbi_id = oldMentor.id;
const blocked = account(10, 'Mentor Gagal Fixture', 'admin', null);
const people = [mentor, peer, operator, forFlutter, forWeb, inactive, noGroup, oldMentor, replacement, blocked];
const groups = [group, swapGroup, emptyGroup];
const sessions = [{
  id: '30000000-0000-4000-8000-000000000001', group_id: group.id,
  judul_materi: 'Sesi Fixture Bersama', tanggal: '2026-12-01', is_open: true,
  created_by: mentor.id, dibuka_at: '2026-12-01T05:00:00Z', profiles: { nama: mentor.nama },
}];

function session(profile) {
  const expires = Math.floor(Date.now() / 1000) + 3600;
  const claim = Buffer.from(JSON.stringify({ sub: profile.id, role: 'authenticated', exp: expires })).toString('base64url');
  return { access_token: 'eyJhbGciOiJIUzI1NiJ9.' + claim + '.fixture',
    refresh_token: 'synthetic-refresh', expires_in: 3600, expires_at: expires,
    token_type: 'bearer', user: { id: profile.id, aud: 'authenticated', email: profile.email,
      created_at: '2026-12-01T00:00:00Z', user_metadata: {}, app_metadata: {} } };
}

function getActor(request) {
  try {
    const token = request.headers.authorization?.split(' ')[1];
    const subject = JSON.parse(Buffer.from(token.split('.')[1], 'base64url')).sub;
    return people.find(p => p.id === subject);
  } catch { return null; }
}

function matches(row, params) {
  return [...params].every(([column, filter]) => {
    if (filter.startsWith('eq.')) return String(row[column]) === filter.slice(3);
    if (filter === 'is.null') return row[column] == null;
    if (filter.startsWith('in.(')) return filter.slice(4, -1).split(',').map(value => value.replace(/^"|"$/g, '')).includes(String(row[column]));
    if (filter.startsWith('ilike.')) return String(row[column]).toLowerCase().includes(filter.slice(6).replaceAll('%', '').toLowerCase());
    return true;
  });
}

createServer(async (req, res) => {
  const url = new URL(req.url, 'http://127.0.0.1');
  res.setHeader('access-control-allow-origin', '*');
  res.setHeader('access-control-allow-methods', 'GET,HEAD,POST,PATCH,OPTIONS');
  res.setHeader('access-control-allow-headers', '*');
  res.setHeader('access-control-expose-headers', 'content-range');
  function send(code, body) {
    res.writeHead(code, { 'content-type': 'application/json' });
    res.end(JSON.stringify(body));
  }
  function respond(rows) {
    if (req.headers.accept?.includes('application/vnd.pgrst.object+json')) {
      if (rows.length === 1) return send(200, rows[0]);
      return send(406, { code: 'PGRST116', message: 'Single record expected',
        details: 'The result contains ' + rows.length + ' rows' });
    }
    return send(200, rows);
  }
  try {
    if (req.method === 'OPTIONS') return send(204, null);
    const actor = getActor(req);
    if (url.pathname === '/auth/v1/token') {
      const form = JSON.parse(await drain(req));
      const found = people.find(p => p.email === form.email && form.password === 'synthetic-only-123');
      return found ? send(200, session(found)) : send(400, { message: 'Invalid fixture credentials' });
    }
    if (url.pathname === '/auth/v1/logout') return send(204, null);
    if (url.pathname === '/auth/v1/user' && actor) return send(200, session(actor).user);
    if (url.pathname === '/rest/v1/rpc/get_my_qr_token') {
      return send(200, actor?.role === 'user' && actor.status_akun === 'aktif' ? 'synthetic-qr-payload' : null);
    }

    if (url.pathname === '/rest/v1/rpc/set_group_mentor' || url.pathname === '/rest/v1/rpc/delete_group_safely') {
      if (actor?.role !== 'super_admin' || actor.status_akun !== 'aktif') {
        return send(403, { code: '42501', message: 'Fixture role denied' });
      }
      const input = JSON.parse(await drain(req));
      const target = groups.find(item => item.id === input.p_group_id);
      if (!target) return send(409, { code: '40001', message: 'Fixture group changed' });
      if (url.pathname.endsWith('/delete_group_safely')) {
        const linked = people.filter(person => person.group_id === target.id);
        if (sessions.some(event => event.group_id === target.id) || (linked.length && !input.p_detach_members)) {
          return send(409, { code: '23503', message: 'Fixture group still linked' });
        }
        for (const person of linked) person.group_id = null;
        groups.splice(groups.indexOf(target), 1);
        return send(200, null);
      }
      if ((target.murabbi_id ?? null) !== input.p_expected_mentor) {
        return send(409, { code: '40001', message: 'Fixture group changed' });
      }
      const next = people.find(person => person.id === input.p_next_mentor);
      if (next?.id === blocked.id) return send(409, { code: '23505', message: 'Simulated assignment conflict' });
      if (next && (next.status_akun !== 'aktif' || next.role !== 'admin' || (next.group_id && next.group_id !== target.id))) {
        return send(400, { code: '22023', message: 'Invalid fixture assignment' });
      }
      const old = people.find(person => person.id === target.murabbi_id);
      if (old) old.group_id = null;
      if (next) next.group_id = target.id;
      target.murabbi_id = next?.id ?? null;
      return send(200, null);
    }

    const table = url.pathname.split('/').at(-1);
    let rows = { profiles: people, groups, sessions, attendances: [] }[table];
    if (!rows) return send(404, { message: 'Unknown fixture resource' });
    rows = rows.filter(row => matches(row, url.searchParams));
    if (req.method === 'PATCH' && table === 'profiles') {
      const payload = JSON.parse(await drain(req));
      if (actor?.status_akun !== 'aktif') return send(403, { message: 'Fixture role denied' });
      if (actor.role === 'super_admin') {
        if (payload.group_id === swapGroup.id && rows.some(row => row.id === blocked.id)) {
          return send(409, { code: '23505', message: 'Simulated fixture assignment conflict' });
        }
        for (const row of rows) {
          row.group_id = payload.group_id;
          for (const item of groups) {
            if (item.murabbi_id === row.id) item.murabbi_id = null;
            if (row.role === 'admin' && item.id === row.group_id) item.murabbi_id = row.id;
          }
        }
        return respond(rows.map(row => ({ id: row.id })));
      }
      if (actor.role !== 'admin' || !actor.group_id ||
          actor.group_id !== payload.group_id) return send(403, { message: 'Fixture role denied' });
      const claimed = rows.filter(row => row.role === 'user' && row.status_akun === 'aktif' && row.group_id === null);
      for (const row of claimed) row.group_id = payload.group_id;
      return respond(claimed.map(row => ({ id: row.id })));
    }
    if (req.method === 'DELETE' && table === 'groups' && actor?.role === 'super_admin' &&
        actor.status_akun === 'aktif') {
      for (const row of rows) {
        if (people.some(person => person.group_id === row.id) || sessions.some(session => session.group_id === row.id)) {
          return send(409, { code: '23503', message: 'Fixture group still linked' });
        }
        groups.splice(groups.indexOf(row), 1);
      }
      return respond(rows.map(row => ({ id: row.id })));
    }
    if (table === 'profiles') {
      const own = url.searchParams.get('id') === 'eq.' + actor?.id;
      if (actor?.status_akun !== 'aktif' || actor?.role === 'user') {
        rows = own ? rows.filter(row => row.id === actor.id) : [];
      }
    } else if (actor?.status_akun !== 'aktif') {
      rows = [];
    }
    res.setHeader('content-range', rows.length ? '0-' + (rows.length - 1) + '/' + rows.length : '*/0');
    if (req.method === 'HEAD') return send(200, null);
    const offset = Number(url.searchParams.get('offset') ?? 0);
    const limit = Number(url.searchParams.get('limit') ?? rows.length);
    return respond(rows.slice(offset, offset + limit).map(row => ({ ...row,
      groups: groups.find(item => item.id === row.group_id) ?? null })));
  } catch {
    return send(500, { message: 'Fixture operation failed' });
  }
}).listen(5191, '127.0.0.1', () => console.log('Operations fixture listening on port 5191'));

async function drain(req) {
  let body = '';
  for await (const part of req) body += part;
  return body;
}
