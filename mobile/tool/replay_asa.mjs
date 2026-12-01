import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { getGrade } from '../../src/lib/grading.js';

export async function replayAsa(db, { owner, mentor, operator, group }) {
  const fixture = JSON.parse(await readFile(new URL('asa_fixture.json', import.meta.url), 'utf8'));
  const code = 'ASA-FIXTURE';
  const emptyCode = 'ASA-EMPTY';
  for (const [total, grade] of fixture.grades) assert.equal(getGrade(total).grade, grade);

  const claims = async (id, body) => {
    await db.exec('set role authenticated');
    try {
      await db.query("select set_config('request.jwt.claim.sub',$1,false)", [id]);
      return await body();
    } finally {
      await db.exec('reset role');
      await db.exec("select set_config('request.jwt.claim.sub','',false)");
    }
  };
  const destination = (await db.query("insert into groups(nama_kelompok) values ('Grup tujuan fixture') returning id")).rows[0].id;
  await db.query('update profiles set group_id=$1 where id=$2', [group, owner]);
  const active = (await db.query('insert into asa_settings(periode,tahun,tanggal,is_active) values ($1,2026,$2,true) returning id',
    [code, fixture.days])).rows[0].id;
  const empty = (await db.query("insert into asa_settings(periode,tahun,tanggal) values ($1,2026,'{}') returning id", [emptyCode])).rows[0].id;
  const alternate = (await db.query("insert into asa_settings(periode,tahun,tanggal) values ('ASA-ALTERNATE',2026,$1) returning id", [fixture.days])).rows[0].id;
  await assert.rejects(db.query('update asa_settings set is_active=true where id=$1', [alternate]), { code: '23505' });
  await claims(operator, async () => {
    await assert.rejects(db.query('select set_active_asa_period($1)', [empty]), { code: '22023' });
    await db.query('select set_active_asa_period($1)', [alternate]);
    assert.equal((await db.query('select id from asa_settings where is_active')).rows[0].id, alternate);
    await db.query('select set_active_asa_period($1)', [active]);
  });

  for (const meeting of fixture.sessions) {
    const { rows: [session] } = await db.query(
      'insert into sessions(group_id,tanggal,judul_materi,created_by,is_open) values ($1,$2,$3,$4,false) returning id',
      [group, meeting.date, meeting.key, mentor]);
    if (meeting.present) {
      await db.query("insert into attendances(session_id,user_id,scanned_by,status) values ($1,$2,$3,'hadir')",
        [session.id, owner, mentor]);
    }
  }
  await db.query('insert into sessions(group_id,tanggal,created_by,is_open) values ($1,$2,$3,false)',
    [destination, fixture.days[0], mentor]);

  await db.query(`insert into daily_worship_logs(user_id,tanggal,shalat_subuh,shalat_dzuhur,
    shalat_ashar,shalat_maghrib,shalat_isya,shalat_dhuha,jumlah_rakaat,tahajjud,bacaan_quran)
    values ($1,$2,$3,$3,$3,$3,$3,$4,$5,$6,$7)`, [
    owner, fixture.days[0], fixture.fullLog.shalat_subuh, fixture.fullLog.shalat_dhuha,
    fixture.fullLog.jumlah_rakaat, fixture.fullLog.tahajjud, JSON.stringify(fixture.fullLog.bacaan_quran),
  ]);
  await db.query('insert into daily_worship_logs(user_id,tanggal,berhalangan) values ($1,$2,true)',
    [owner, fixture.days[1]]);
  await db.query('insert into penilaian_asa(user_id,periode,posttest) values ($1,$2,$3)',
    [owner, code, fixture.expected.posttest]);

  const calculate = (period = code, posttest = null) => db.query(
    'select calculate_penilaian($1,$2,null,null,null,$3,null)', [owner, period, posttest]);
  const recalculate = () => db.query('select calculate_penilaian($1,$2)', [owner, code]);
  const read = async () => (await db.query(
    'select kehadiran as attendance, amalan_yaumi as worship, posttest from penilaian_asa where user_id=$1 and periode=$2',
    [owner, code])).rows[0];
  await claims(mentor, async () => {
    await assert.rejects(calculate(emptyCode), { code: '22023' });
    await recalculate();
    assert.deepEqual(await read(), {
      attendance: fixture.expected.attendance,
      worship: fixture.expected.worship,
      posttest: fixture.expected.posttest,
    });
    await calculate();
    assert.equal((await read()).posttest, fixture.expected.posttest);
    assert.equal((await db.query('select * from get_penilaian_with_profile($1,$2)', [code, group])).rows.length, 1);
  });

  await claims(owner, async () => {
    assert.deepEqual((await db.query('select posttest from penilaian_asa where periode=$1', [code])).rows, []);
    const totals = (await db.query('select kehadiran, amalan_yaumi from penilaian_user_view where periode=$1', [code])).rows;
    assert.deepEqual(totals, [{ kehadiran: 50, amalan_yaumi: 85 }]);
    await assert.rejects(db.query('select posttest from penilaian_user_view'), { code: '42703' });
    await assert.rejects(calculate(), { code: '42501' });
    await assert.rejects(recalculate(), { code: '42501' });
    await assert.rejects(db.query('select * from get_penilaian_with_profile($1,$2)', [code, group]), { code: '42501' });
  });

  await db.query('update penilaian_asa set posttest=null where user_id=$1 and periode=$2', [owner, code]);
  await claims(mentor, async () => {
    await recalculate();
    assert.equal((await read()).posttest, null);
    await calculate(code, 0);
    assert.equal((await read()).posttest, 0);
  });
  await db.query('update profiles set group_id=$1 where id=$2', [destination, owner]);
  await claims(mentor, async () => {
    await assert.rejects(calculate(), { code: '42501' });
    assert.equal((await db.query('select tanggal from daily_worship_logs where user_id=$1', [owner])).rows.length, 0);
    assert.equal((await db.query('select * from penilaian_user_view where user_id=$1', [owner])).rows.length, 0);
  });
  await claims(operator, async () => {
    await recalculate();
    assert.equal((await read()).attendance, fixture.expected.afterMove);
    assert.equal((await read()).worship, 85);
  });
  await db.query("update profiles set status_akun='nonaktif' where id=$1", [mentor]);
  await claims(mentor, async () => {
    await assert.rejects(recalculate(), { code: '42501' });
    await assert.rejects(db.query('select * from get_penilaian_with_profile($1,$2)', [code, group]), { code: '42501' });
  });
  await db.query("update profiles set status_akun='aktif' where id=$1", [mentor]);
  await assert.rejects(db.query('delete from asa_settings where id=$1', [active]), { code: '23503' });

  console.log('ASA contract verified: formula, atomic activation, reassignment, imported Posttest, safe projection, and authorized staff access.');
}
