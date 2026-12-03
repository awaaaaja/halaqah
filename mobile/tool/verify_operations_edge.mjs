import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { runInNewContext } from 'node:vm';
import { stripTypeScriptTypes } from 'node:module';

const source = await readFile(new URL('../../supabase/functions/admin-create-user/index.ts', import.meta.url), 'utf8');
let handle;
const caller = '10000000-0000-4000-8000-000000000001';
const target = '10000000-0000-4000-8000-000000000002';
const rows = {
  [caller]: { id: caller, role: 'super_admin', status_akun: 'aktif' },
  [target]: { id: target, role: 'user', status_akun: 'aktif',
    group_id: '20000000-0000-4000-8000-000000000001', qr_token: 'fixture-omitted' },
};
let failProfile = false;
let failCleanup = false;
let createdAuthOptions;
const client = {
  auth: {
    getUser: async jwt => jwt === 'original-fixture-token' ? { data: { user: { id: caller } } }
      : { data: { user: null }, error: { message: 'fixture failure' } },
    admin: {
      createUser: async options => {
        createdAuthOptions = options;
        return { data: { user: { id: target } } };
      },
      deleteUser: async () => failCleanup ? { error: {} } : { error: null },
    },
  },
  from: () => {
    let id, projection, update;
    const query = {
      select(fields) { projection = fields; return query; },
      update(payload) { update = payload; return query; },
      eq(_, value) { id = value; return query; },
      async single() {
        if (update && failProfile) return { data: null, error: {} };
        if (update) Object.assign(rows[id], update);
        const data = Object.fromEntries(projection.split(',').map(key => [key, rows[id][key]]));
        return { data, error: null };
      },
    };
    return query;
  },
};
const stripped = source.replace(/^import .*$/gm, '');
runInNewContext(stripTypeScriptTypes(stripped), {
  Response, Request,
  createClient: () => client,
  Deno: { env: { get: () => 'fixture-only' }, serve: callback => handle = callback },
});

function invoke(body, token = 'original-fixture-token') {
  return handle(new Request('http://127.0.0.1/functions/v1/admin-create-user', {
    method: 'POST', headers: token ? { Authorization: 'Bearer ' + token } : {},
    body: JSON.stringify(body),
  }));
}
const detach = { _action: 'update', user_id: target, group_id: null };
assert.equal((await invoke(detach, '')).status, 401);
rows[caller].role = 'admin';
assert.equal((await invoke(detach)).status, 403);
rows[caller].role = 'super_admin';
rows[caller].status_akun = 'nonaktif';
assert.equal((await invoke(detach)).status, 403);
rows[caller].status_akun = 'aktif';
const valid = await invoke(detach);
assert.equal(valid.status, 200);
assert.equal(rows[target].group_id, null);
const result = await valid.json();
assert.deepEqual(Object.keys(result.profile).sort(), ['group_id', 'id', 'role', 'status_akun']);
assert.equal((await invoke({ ...detach, user_id: caller, role: 'user' })).status, 409);
const create = { _action: 'create', nama: 'Synthetic', email: 'user@example.invalid',
  role: 'user', password: 'fixture-only-123' };
assert.equal((await invoke(create)).status, 200);
assert.equal(createdAuthOptions?.email_confirm, true);
assert.equal(rows[target].status_akun, 'aktif');
failProfile = true;
assert.equal((await invoke(create)).status, 400);
failCleanup = true;
assert.equal((await invoke(create)).status, 503);
console.log('Edge verified caller authorization, explicit detach, minimal projection, active account creation without a confirmation email, and provisioning rollback outcomes.');
