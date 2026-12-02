import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

import {
  tahfidzReportHeadings,
  tahfidzReportRows,
} from '../../src/lib/tahfidz/report.js';

const fixture = JSON.parse(
  readFileSync(
    fileURLToPath(new URL('./tahfidz_report_fixture.json', import.meta.url)),
    'utf8',
  ),
);

assert.equal(tahfidzReportHeadings.length, 7);
assert.deepEqual(tahfidzReportRows(fixture.items), fixture.expected_rows);

const serialized = JSON.stringify(tahfidzReportRows(fixture.items));
for (const fragment of fixture.forbidden_fragments) {
  assert.equal(serialized.includes(fragment), false);
}

console.log(
  'Tahfidz report parity verified: web projection matches the shared fixture, drops identity/comment/token fields, and keeps WIB ordering.',
);
