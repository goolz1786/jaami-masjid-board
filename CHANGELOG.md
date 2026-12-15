# Changelog

## 2026-12-15 — Ramadan countdown and landscape display

- Place the rotating Hadith beside featured programmes on the landscape board and narrow the programme picture. Enlarge the gold pattern around the clock.
- Add a Ramadan countdown with artwork, an on/off switch and an editable start date. The community notice panel returns on the chosen date.
- Use Jamiatul Ulama South Africa's calendar as a backup when Jamiatul Ulama KZN is unavailable. Identify backup dates as estimated and keep the manual override.
- Verify that board processes have exited after a Windows shutdown race. The upgrade and forced rollback rehearsals preserved sample settings, scheduled notices and media.

[Windows release](https://github.com/goolz1786/jaami-masjid-board/releases/tag/windows-2026-12-15-clock) · [Windows rehearsal results](https://github.com/goolz1786/jaami-masjid-board/actions/runs/49480749715)

## 2026-12-03 — Dependency security update candidate

- Pin transitive `ws` to 8.23.1 and Terser to 5.51.4 to address the WebSocket automatic-pong memory exhaustion and Terser input source-map content disclosure advisories. Retain the existing Wrangler and Cloudflare Vite plugin versions to limit unrelated changes.
- Regression checks exercise the affected WebSocket behavior and Terser source-map output. See the [dependency review](docs/DEPENDENCY-REVIEW-2026-12-03.md) for Cloudflare's separate bundled WebSocket copy, including the local inspector, and remaining target-PC verification.

## 2026-12-02 — Individual notice deletion

- Keep one deletion confirmation in flight per admin session, show progress and errors in the confirmation, and require a separate confirmation for each subsequent notice.
- Exercise deletion against an isolated SQLite database containing active, disabled and archived posters. The cause of the reported separate delete requests on the masjid PC remains unconfirmed.

## 2026-12-02 — Windows login configuration check

- Check an existing installation's session secret before the Windows updater or installer stops its service. Missing, invalid, duplicate or uncheckable secrets stop the operation while preserving the existing configuration and board data.
- The check deliberately does not rotate existing secrets, because legacy password hashes can depend on the previous value. The update guide explains the required administrator review.
- Windows upgrade and rollback fixtures cover the login configuration that previously caused a 503. Target-server upgrade acceptance remains separate from these fixture tests.

## Portrait poster playback

- The portrait board checks uploaded JPEG, PNG and WebP dimensions before decoding, draws them at up to 1920 pixels on the long edge, and releases the temporary image when finished.
- Portrait PDF pages use the same display size limit. The poster stays on screen for its full slot after loading. Oversized or failed posters fall back and the rotation continues.
- Existing media stays in the library. If an oversized image cannot display, make a new copy at 1080 by 1920 and use that copy on the notice.

## 2026-11-30 — Windows upgrade staging and Janazah editing

- Display imported Janazah pickup, salaah and burial times in the site's Johannesburg scheduling convention. Preserve the exact imported timestamps when editing other fields.
- Check the board runner, worker processes and listener before creating a backup or attempting a restart. A detached worker with uncertain ownership stops maintenance and recovery attempts until it is identified.
- Build the Windows update separately while the existing board runs. Verify the backup and the staged copy of the database and uploads before switching folders. If activation fails, restore the retained previous installation and task definitions. Keep the failed candidate for recovery of any newer data.
- The Windows release still requires the masjid server check in the update plan.

## 2026-11-28 — Display corrections and Windows upgrade review

- Use the active donation campaign's QR image or URL before falling back to the default fund. Keep a generated QR tied to its current destination during rotation.
- Remove the dashboard's unmeasured TV status. If the first admin data load fails, offer a retry and wait for saved data before showing editors.
- Check that the previous build, lockfile, credentials and D1 database exist before the Windows upgrader stops the board. Report the Node and npm versions and the npm exit status if the build fails.
- Keep the live Windows upgrade on hold. See the [app review and update plan](docs/UPDATE-PLAN-2026-11-28.md) for the remaining work and rehearsal steps.

## 2026-11-09 — Windows upgrade warning

- Mark both 8 November recovery previews as unsuitable for installation. The masjid server created a verified backup but the later preview failed in the production build with Windows status `0xC0000374`; the previous application was restored. The component and underlying cause remain unconfirmed.
- Correct the upgrade documentation: automatic service setup rejects locations other than `%SystemDrive%\JaamiMasjidBoard`, even if an `-InstallPath` argument is supplied.
- Document an unresolved watchdog limitation: a detached board worker without a recorded runner or port 3000 listener may go undetected, and the watchdog can still request a restart. This does not establish that recovery will succeed.

## 2026-11-08 — Upgrade shutdown correction

- Check for unexpected board processes before stopping the existing service. Stop a verified runner's process tree and wait for its children to exit before taking the rollback backup; leave unverified processes untouched.
- The earlier recovery preview failed to back up a database locked by a separate board worker on the masjid PC. The update stopped before copying files, but the previous service required manual recovery. The worker's original detachment cause remains unconfirmed.
- Tested with an actual exclusively locked test database, a disposable board runtime and simulated upgrade failures. Scheduled-task shutdown, installation ACL changes and recovery still require verification on the target server.

## 2026-11-08 — Windows service recovery

- Prevent old locked log files and ordinary native warning output from stopping a new board launch. Give each run separate logs, reduce routine request logging and treat any unexpected worker exit as a failure for the scheduled-task retry policy.
- Add a watchdog that checks the board, verifies the scheduled task and process ownership, and attempts bounded recovery after repeated failures. Unknown processes and task definitions are left untouched.
- Coordinate the watchdog with manual stops, backups, upgrades and uninstall; retain existing data and rollback backups. Extend diagnostics and add a [Windows recovery guide](docs/WINDOWS-RECOVERY.md).
- Verify with isolated Windows failure simulations, a real disposable Wrangler process, preservation tests, the application suite, TypeScript and build. Actual scheduled-task registration, ACL migration and reboot on the masjid server still require a controlled acceptance test.

## 2026-11-02 — Webhook timestamp compatibility

- Accept ISO 8601 timestamps with optional fractional seconds and an explicit timezone, including JavaScript's standard millisecond format. Malformed timestamps remain rejected.

## 2026-11-02 — Mayyit notice webhook

- Add an optional, authenticated webhook for external systems to send Janazah notices to the Community Board immediately.
- Validate notice fields and timestamps, reject expired notices, and prevent duplicate notices when deliveries are retried.
- Add an additive database migration and a [setup and integration guide](docs/MAYYIT-WEBHOOK.md) covering authentication, example requests, responses and deployment requirements.
- Keep the endpoint disabled until a separate secret is configured. A secure HTTPS or private Tailscale connection must be arranged and tested for the actual installation.
- Verify with 120 automated tests, a TypeScript check, a production build and isolated local webhook tests. Existing board data is preserved during the schema upgrade.

## 2026-10-30 — Access controls and deployment hardening

- Make unpublished uploads private while keeping published TV images/PDFs accessible, including existing same-origin absolute links.
- Add origin checks, streamed request limits, JSON content-type enforcement and server-side account/content validation. Hide account/audit records from editors.
- Remove default-password bootstrap and session-secret fallbacks. Preserve existing accounts and require stronger new passwords.
- Protect all startup paths, fix npm/Docker credential loading and preserve literal password characters. Restrict Windows permissions and use LocalService; reject unsupported upgrade locations before replacement.
- Remove unused CLI dependencies and apply targeted patches. Clean installation and npm audit report zero known vulnerabilities.
- Retain LAN HTTP login by owner request. HTTPS, actual Windows service acceptance and full Docker startup remain deployment work. See the [security review](docs/SECURITY-REVIEW.md) for verification and limitations.

Earlier entries describe their respective release dates. The current security review supersedes their outstanding-finding lists.

## 2026-10-29 — Security hardening

- Disable Wrangler's local data explorer and observability interface in the Windows and Docker startup paths. A local-server test confirmed the explorer was available without application login before the change and returned 404 after it.
- Limit sign-in attempts per account to five in a 15-minute window. Successful sign-in clears the counter; an account that reaches the limit must wait for the window to expire.
- Reject uploads whose file signature does not match the declared image or PDF type, reject cross-origin browser uploads, and prevent browsers from sniffing served media types.
- Exclude unrelated `output` and `sites` folders from Windows update packages and upgrade copies.
- Update dependencies to address several reported advisories. See [security review](docs/SECURITY-REVIEW.md) for remaining risks and deployment limits.

## 2026-10-29 — Notice previews and Windows update guide

### Added

- Preview notices in their TV layout before saving or publishing them.
- Show poster thumbnails and explanations for administration actions.
- Include a Windows update guide with backup, verification and recovery steps.

### Improved

- Share display state handling between the main and community boards and their previews.
- Update Windows upgrade instructions to keep existing configuration and board data.
- Expand automated coverage for previews and Windows upgrade contracts.

### Verification and security review

- Automated tests: 95 passed. TypeScript check and production build passed.
- Existing security regression tests cover session revocation and public-state filtering.
- A dependency audit on 29 October 2026 reported outstanding advisories, including packages used by development tooling. Their presence does not by itself establish that the running board is exploitable; dependency upgrades and applicability require further review.
- The Windows installer permits access from the local subnet and Tailscale. Network access to the admin page uses HTTP by default, so credentials and session cookies are not encrypted in transit. Restrict access to trusted networks and use an appropriately configured HTTPS endpoint if remote administration is needed.
- The login route has no application-level rate limiting. Uploaded media URLs are accessible without signing in; avoid uploading confidential material.
- The supplied Windows installer asks for an administrator password and creates a random session secret. Other deployment methods must also configure strong, unique values rather than relying on example or development defaults.

This review is not an independent penetration test and does not verify the security of a particular installation, its network, or its backups.
