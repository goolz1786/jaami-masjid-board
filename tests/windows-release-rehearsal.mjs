import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFile, writeFile } from 'node:fs/promises';
import { join } from 'node:path';

const [, , mode, workspace, posterPath] = process.argv;
assert.equal(process.env.RUNNER_ENVIRONMENT, 'github-hosted');
assert.ok(mode === 'seed' || mode === 'verify');
const base = 'http://127.0.0.1:3000';
const marker = 'SYNTHETIC WINDOWS REHEARSAL NOTICE';
const hash = (bytes) => createHash('sha256').update(bytes).digest('hex');
const fixtureFile = join(workspace, 'synthetic-expectations.json');
const login = await fetch(base + '/api/auth/login', {
  method: 'POST',
  headers: { 'Content-Type': 'application/json', Origin: base },
  body: JSON.stringify({
    username: 'rehearsal-admin',
    password: 'Rehearsal-Only-Password-2026!',
  }),
});
assert.equal(login.status, 200, 'Synthetic admin sign-in must work');
const cookie = login.headers.getSetCookie()[0].split(';')[0];
const auth = { Cookie: cookie, Origin: base };

async function read(path, authenticated = false) {
  const result = await fetch(new URL(path, base), {
    headers: authenticated ? auth : {},
    signal: AbortSignal.timeout(15000),
  });
  assert.equal(result.status, 200, path);
  return result;
}

if (mode === 'seed') {
  const bytes = await readFile(posterPath);
  const form = new FormData();
  form.set('file', new Blob([bytes], { type: 'image/webp' }), 'rehearsal.webp');
  const upload = await fetch(base + '/api/admin/upload', {
    method: 'POST', headers: auth, body: form,
  });
  assert.equal(upload.status, 200, 'Synthetic poster upload failed');
  const { url } = await upload.json();
  assert.ok(url?.startsWith('/api/media/'));
  const result = await fetch(base + '/api/admin/data', {
    method: 'POST',
    headers: { ...auth, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      entity: 'content', action: 'save', payload: {
        id: 0, title: marker, subtitle: '', body: 'Fixture for offline rollback',
        type: 'EXTERNAL_POSTER', displayProfile: 'COMMUNITY', zone: 'COMMUNITY_POSTERS',
        imageUrl: url, icon: 'megaphone', qrUrl: '',
        details: { posterMimeType: 'image/webp' }, enabled: true, archived: false,
        sortOrder: 10, displayDuration: 12, startAt: '', endAt: '2035-01-01T10:00',
        recurringWeekdays: [], priority: 'NORMAL', takeover: false,
      },
    }),
  });
  assert.equal(result.status, 200, 'Synthetic notice save failed');
  await writeFile(fixtureFile, JSON.stringify({ url, hash: hash(bytes) }));
}

const fixture = JSON.parse(await readFile(fixtureFile, 'utf8'));
const admin = await (await read('/api/admin/data', true)).json();
const notice = admin.contentItems.find(({ title }) => title === marker);
assert.ok(notice);
assert.equal(notice.endAt, '2035-01-01T10:00');
assert.equal(notice.imageUrl, fixture.url);
const state = await (await read('/api/state')).json();
assert.ok(state.contentItems.some(({ id }) => id === notice.id));
const image = await read(fixture.url);
assert.equal(hash(Buffer.from(await image.arrayBuffer())), fixture.hash);
await read('/display/main');
await read('/display/community');
console.log('PASS: existing admin login, published notice and schedule, byte-identical R2 upload and both display routes.');
