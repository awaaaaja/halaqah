import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';

if (process.argv.length !== 4) {
  throw new Error('Pass the temporary dependency folder and the exported Flutter fixture PNG.');
}

const require = createRequire(import.meta.url);
const load = name => require(resolve(process.argv[2], 'node_modules', name));
const { PNG } = load('pngjs');
const { BinaryBitmap, HybridBinarizer, QRCodeReader, RGBLuminanceSource } = load('@zxing/library');
const QRCode = require('qrcode');
const token = '0123456789abcdef0123456789abcdef';

function decode(bytes) {
  const { data, width, height } = PNG.sync.read(bytes);
  const luminance = new Uint8ClampedArray(width * height);
  for (let index = 0; index < luminance.length; index++) {
    const pixel = index * 4;
    luminance[index] = (data[pixel] + 2 * data[pixel + 1] + data[pixel + 2]) / 4;
  }
  const source = new RGBLuminanceSource(luminance, width, height);
  return new QRCodeReader().decode(new BinaryBitmap(new HybridBinarizer(source))).getText();
}

const web = await QRCode.toBuffer(token, { width: 300, margin: 2, color: { dark: '#000000', light: '#FFFFFF' } });
assert.equal(decode(web), token);
assert.equal(decode(await readFile(process.argv[3])), token);
console.log('Web QR and Flutter card PNG decode to the same raw synthetic payload.');
