# Dependency review — 3 December 2026

The 2 December lockfile reported five npm findings. Four high-severity entries (`ws`, Miniflare, Wrangler and the Cloudflare Vite plugin) trace to [GHSA-37g9-w4hg-h9qr](https://github.com/advisories/GHSA-37g9-w4hg-h9qr), an unbounded automatic-pong memory exhaustion issue. One moderate Terser entry traces to [GHSA-6jpm-p5cq-9q44](https://github.com/advisories/GHSA-6jpm-p5cq-9q44), which can include input source content in an output map when source inclusion was disabled. The presence of a dependency is not by itself proof that a particular attack path is exposed.

The candidate retains the previously rehearsed Wrangler 4.155.0 and Cloudflare Vite plugin 1.66.0, and uses npm overrides for external `ws` 8.23.1 and Terser 5.51.4. The old lockfile's externally resolved copies were `ws` 8.21.0 / 8.22.0 and Terser 5.51.2. `tests/dependency-security.test.ts` exercises the two reported behaviors, and the lockfile records the patched versions.

## Bundled-code limitation

The inspected Wrangler, Miniflare and Cloudflare Vite plugin distributions also contain separately **bundled `ws` 8.21.0** code. npm overrides do not replace code already bundled into another published package. Source inspection found a bundled copy used by Wrangler's local inspector proxy WebSocket client, which is enabled by default in `wrangler dev`; the inspector defaults to loopback and its internal connection uses an authorization secret. Other bundled uses include Cloudflare's container SSH, tail and remote-development paths. The normal board launcher uses local `wrangler dev`, so the inspector path is relevant; whether a remote or local attacker can exploit this path in the board's actual setup is unverified. This is not proof of non-exploitability or a complete vendor security assessment.

The inspected newer Wrangler 4.170.0 and Cloudflare Vite plugin 1.70.2 distributions also still contained bundled `ws` 8.21.0 code. The external-package behavioral test does not test those bundled copies. Monitor Cloudflare for an upstream fix and reassess the bundled code before removing this note. Do not use container SSH, tail or remote-development commands as part of this board deployment. Keep the inspector on its default loopback address and restrict server access.

`npm audit` assesses the dependency graph and does not establish that vendored code is patched. A clean result is therefore not a claim that every copy or attack path is free of vulnerabilities. The board still uses LAN HTTP login by the owner's choice; keep port 3000 restricted to trusted networks.

## Windows rollout

This is a source candidate, not evidence that the masjid server was updated. The Windows installer builds with its locked dependencies and preserves the existing configuration and data through its staged-upgrade process. The Windows CI rehearsal uses synthetic data on a disposable runner; it cannot prove that a build or upgrade will succeed on the actual masjid PC. Keep the verified backups and failed-update folder. Before any installation, validate the exact package and its prerequisites in an environment matching that PC, then check login, uploaded media, both displays and reboot behavior on the target during a planned maintenance window. The two 8 November previews remain **DO NOT INSTALL**.
