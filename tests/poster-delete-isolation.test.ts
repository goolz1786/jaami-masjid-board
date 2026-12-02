import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { sqliteD1 } from './helpers/sqlite-d1';

const fixture = vi.hoisted(() => ({ env: { DB: undefined as unknown as D1Database } }));
vi.mock('cloudflare:workers', () => ({ env: fixture.env }));

let store: ReturnType<typeof sqliteD1>;

beforeEach(async () => {
  vi.resetModules();
  store = sqliteD1();
  fixture.env.DB = store.db;
  const { ensureSchema } = await import('../lib/server-schema');
  await ensureSchema();
  store.sqlite.exec(`
    INSERT INTO settings (id, data, updated_at) VALUES (3, '{}', 'now');
    INSERT INTO content_items (id,type,zone,title,enabled,archived,created_at,updated_at)
    VALUES (101,'EXTERNAL_POSTER','COMMUNITY_POSTERS','active',1,0,'now','now'),
           (102,'EXTERNAL_POSTER','COMMUNITY_POSTERS','delete',0,0,'now','now'),
           (103,'EXTERNAL_POSTER','COMMUNITY_POSTERS','inactive',0,0,'now','now'),
           (104,'EXTERNAL_POSTER','COMMUNITY_POSTERS','archived',0,1,'now','now');
  `);
});

afterEach(() => store.sqlite.close());

it('deletes only the selected poster and keeps other inactive posters in the admin list', async () => {
  const { deleteContentItem, readState } = await import('../lib/server-data');
  expect((await readState(true, true)).contentItems.map((item) => item.id)).toEqual([101, 102, 103, 104]);
  await deleteContentItem(102);
  expect((await readState(true, true)).contentItems.map((item) => item.id)).toEqual([101, 103, 104]);
});
