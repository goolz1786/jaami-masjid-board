import { createRequire } from 'node:module';
import { once } from 'node:events';
import { resolve } from 'node:path';
import { minify } from 'terser';
import { expect, it } from 'vitest';

it('does not include original sources when source maps explicitly exclude them', async () => {
  const input = {
    version: 3,
    sources: ['private-input.js'],
    sourcesContent: ['private source marker'],
    names: [],
    mappings: 'AAAA',
  };
  const result = await minify('console.log(1);', {
    sourceMap: { content: JSON.stringify(input), includeSources: false },
  });
  expect(result.map).toBeTruthy();
  expect(JSON.parse(result.map as string).sourcesContent).toBeUndefined();
});

it('bounds automatic pongs when a WebSocket peer stops reading', async () => {
  const parents = [
    'node_modules/@cloudflare/vite-plugin/package.json',
    'node_modules/miniflare/package.json',
    'node_modules/wrangler/node_modules/miniflare/package.json',
  ];
  const resolved = new Set(parents.map((parent) => createRequire(resolve(parent)).resolve('ws')));
  for (const path of resolved) {
    const WebSocket = createRequire(import.meta.url)(path);
    const server = new WebSocket.WebSocketServer({ port: 0, maxPendingAutoPongs: 1 });
    await once(server, 'listening');
    const client = new WebSocket(`ws://127.0.0.1:${server.address().port}`);
    let peer: { pong: (...args: unknown[]) => void; terminate: () => void; readyState: number; once: (event: string, callback: () => void) => void } | undefined;
    try {
      [peer] = await once(server, 'connection');
      // Model a congested transport by leaving the first pong unfinished.
      peer!.pong = () => {};
      await once(client, 'open');
      const closed = new Promise<void>((done) => {
        const timeout = setTimeout(done, 2000);
        peer!.once('close', () => { clearTimeout(timeout); done(); });
      });
      client.ping('one');
      client.ping('two');
      await closed;
      expect(peer!.readyState, `unbounded automatic pongs in ${path}`).not.toBe(WebSocket.OPEN);
    } finally {
      client.terminate();
      peer?.terminate();
      await new Promise<void>((done) => server.close(() => done()));
    }
  }
}, 10000);
