import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { createServer as createHttpServer } from 'node:http';
import { fileURLToPath } from 'node:url';
import { createServer as createViteServer } from 'vite';
import { pairingFixture } from './replay_tahfidz_pairing.mjs';

// Loopback-only bridge for the real clients and a disposable PostgreSQL replay.
export async function replayTahfidzClients(db) {
  const { reciter, first, target, asActor } = await pairingFixture(db);
  const root = fileURLToPath(new URL('../../', import.meta.url));
  const params = {
    create_target: ['p_juz:smallint[]','p_request_id:uuid','p_target_date:date','p_replace:boolean'],
    create_session: ['p_target_id:uuid','p_surah:smallint','p_ayah_start:smallint','p_ayah_end:smallint','p_activity_type:text','p_assessment_mode:text','p_request_id:uuid'],
    issue_pairing: ['p_session_id:uuid','p_expected_revision:int','p_request_id:uuid'],
    claim_pairing: ['p_request_id:uuid','p_qr_token:text','p_manual_code:text'],
    confirm_pairing: ['p_session_id:uuid','p_expected_revision:int','p_request_id:uuid'],
    get_session: ['p_session_id:uuid'],
  };
  async function rpc(actor, name, args) {
    const operation = /^tahfidz_([a-z_]+)_v1$/.exec(name)?.[1];
    const signature = Object.hasOwn(params, operation) ? params[operation] : null;
    if (!signature) throw Error('Fixture RPC not supported');
    const fields = signature.map(item => item.split(':'));
    const sql = fields.map(([key,type], i) => key + ' => $' + (i + 1) + '::' + type).join(',');
    const values = fields.map(([key]) => args[key] ?? null);
    return asActor(actor, async () => (await db.query('select ' + name + '(' + sql + ') as value', values)).rows[0].value);
  }

  const vite = await createViteServer({
    root, configFile: false, envDir: false, appType: 'custom',
    server: { middlewareMode: true, watch: null, ws: false },
    optimizeDeps: { noDiscovery: true },
    resolve: { alias: { '@': fileURLToPath(new URL('../../src', import.meta.url)) } },
    define: { 'import.meta.env.VITE_SUPABASE_URL': JSON.stringify('http://127.0.0.1:1'),
      'import.meta.env.VITE_SUPABASE_ANON_KEY': JSON.stringify('synthetic-fixture') },
  });
  let issued;
  let web;
  const server = createHttpServer(async (req,res) => {
    res.setHeader('content-type','application/json');
    try {
      const body = [];
      for await (const part of req) body.push(part);
      const input = body.length ? JSON.parse(Buffer.concat(body)) : {};
      let data;
      if (req.url === '/web/issue' && req.method === 'POST') {
        const created = await web.createSession({targetId:target.target_id,surahNo:2,ayahStart:139,ayahEnd:140,
          activityType:'ziyadah',assessmentMode:'listening',requestId:randomUUID()});
        issued = await web.issuePairing({sessionId:created.sessionId,revision:created.revision,requestId:randomUUID()});
        data = {qr:issued.qrPayload,id:created.sessionId};
      } else if (req.url === '/web/confirm' && req.method === 'POST') {
        const session = await web.getSession(issued.session.sessionId);
        const confirmed = await web.confirmPairing({sessionId:session.sessionId,revision:session.revision,requestId:randomUUID()});
        data = {revision:confirmed.revision};
      } else if (req.url === '/web/claim' && req.method === 'POST') {
        const claim = await web.claimPairing({manualCode:input.code,requestId:randomUUID()});
        assert.equal(claim.ok,true);
        const confirmed = await web.confirmPairing({sessionId:claim.session.sessionId,revision:claim.session.revision,requestId:randomUUID()});
        data = {id:confirmed.sessionId,revision:confirmed.revision};
      } else if (req.method === 'POST' && req.url?.startsWith('/rest/v1/rpc/')) {
        assert.equal(req.headers.authorization,'Bearer flutter-synthetic');
        data = await rpc(first,req.url.split('/').at(-1),input);
      } else {
        res.statusCode = 404;
        data = {message:'NOT_FOUND'};
      }
      res.end(JSON.stringify(data));
    } catch (error) {
      res.statusCode = 400;
      res.end(JSON.stringify({message:error.code ? error.message : 'FIXTURE_FAILED',code:error.code ?? 'P0001'}));
    }
  });
  try {
    const { createTahfidzApi } = await vite.ssrLoadModule('/src/lib/tahfidz/api.js');
    web = createTahfidzApi({rpc: async (name,args) => ({data: await rpc(reciter,name,args)})});
    await new Promise((resolve,reject) => server.once('error',reject).listen(0,'127.0.0.1',resolve));
    const port = server.address().port;
    const args = ['test','--no-pub','test/tahfidz_clients_test.dart','--dart-define=TAHFIDZ_BRIDGE_PORT=' + port];
    await new Promise((resolve,reject) => {
      const child = process.platform === 'win32'
        ? spawn('cmd.exe',['/d','/c','flutter',...args], {cwd:root + 'mobile',stdio:'inherit'})
        : spawn('flutter',args,{cwd:root + 'mobile',stdio:'inherit'});
      child.on('error',reject).on('exit',code => code === 0 ? resolve() : reject(Error('Flutter parity test failed')));
    });
  } finally {
    server.closeAllConnections();
    await Promise.all([new Promise(resolve => server.close(resolve)),vite.close()]);
  }
}
