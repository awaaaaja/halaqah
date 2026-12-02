import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { planTargetMilestones } from '../../src/lib/tahfidz/quranMeta.js';
import { tahfidzReportRows } from '../../src/lib/tahfidz/report.js';

const sample = JSON.parse(await readFile(new URL('./tahfidz_staff_fixture.json',import.meta.url),'utf8'));
assert.deepEqual(tahfidzReportRows(sample.items),sample.rows);
const split = planTargetMilestones([1,2,30]);
assert.deepEqual(split.filter(x => x.surahNo===2).map(x => [x.juzNo,x.ayahStart,x.ayahEnd]),[[1,1,141],[2,142,252]]);
assert.deepEqual(split.at(-1),{juzNo:30,surahNo:114,ayahStart:1,ayahEnd:6,sequence:split.length,totalAyahs:6});
console.log('Tahfidz web Quran boundary and shared report rows passed.');
