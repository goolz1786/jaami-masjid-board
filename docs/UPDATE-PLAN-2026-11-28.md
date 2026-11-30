# Jaami’ Masjid Board update plan

**28 November 2026 · Keep the current Windows installation running.**

The two [8 November recovery previews](https://github.com/goolz1786/jaami-masjid-board/releases) are marked **DO NOT INSTALL**. The later preview verified a backup, then the production build ended with Windows status `0xC0000374` and the old board was restored. The failing native component and cause are still unknown. The latest regular GitHub release is the [2 November webhook release](https://github.com/goolz1786/jaami-masjid-board/releases/tag/windows-2026-11-02-webhook). Confirm the installed version on the masjid PC before choosing a rollback point.

## Changes in this source update

- A donation with its own QR link uses that link even when the default fund has an uploaded QR image. When the slide changes, the previous generated code disappears immediately if the destination changed.
- The admin dashboard no longer claims the TVs are online. If the first data request fails, it offers a retry before showing editable settings or content.
- The Windows upgrader checks that the existing credentials, dependency lockfile, server build, client JavaScript and D1 database are present and nonempty before stopping the board. Archive verification still checks the files it copies. A full restore needs a separate rehearsal.
- The installer prints its Node and npm versions before building and includes the npm exit status in build failures. The underlying Windows crash remains open.

## Remaining checks before the next Windows release

The 30 November fixes build the update separately, verify the data copy before switching versions, and retain the complete previous installation and task definitions for rollback. Maintenance and the watchdog now detect a detached worker before trying to start the board again. Imported Janazah times display in Johannesburg time in the editor, with the original timestamp preserved unless that time is edited.

1. **Check the masjid PC.** Record its Windows and Node versions and the earlier crash details. Rehearse the exact candidate on compatible Windows before choosing a release for that PC.
2. **Verify activation and automatic rollback.** Confirm the old installation still works after a failed build, and after a deliberate activation failure. The previous app, task definitions, database and uploads must be usable without an online reinstall. Check both displays after a planned reboot on the target environment.
3. **Investigate detached workers before restarting.** The updated scripts halt when a worker cannot be safely identified. Use the [Windows recovery notes](WINDOWS-RECOVERY.md).

## Dependency review

Based on the committed lockfile and npm registry on 27–28 November. The lockfile audit reported **zero known advisories** across the full dependency tree.

| Package | Locked | npm latest | Plan |
| --- | --- | --- | --- |
| React, React DOM and React Server DOM Webpack | 19.3.1 | 19.3.1 | Keep the three versions aligned |
| Vinext / Vite | 1.4.0 / 8.3.5 | 1.4.7 / 8.4.0 | Test together in a separate Windows build update |
| Wrangler | 4.155.0 | 4.169.0 | Test local D1, R2 uploads and reboot before bumping |
| PDF.js | 6.3.289 | 6.5.438 | Test thumbnails, fullscreen preview and older display browsers |
| Drizzle ORM | 0.45.2 | 0.45.4 | Check an upgrade against a copy of the existing database |

Keep the dependency lockfile for the first Windows rehearsal so there is a baseline for the build crash. Record the installed Node and npm versions. Choose a [supported Node LTS version](https://nodejs.org/en/about/previous-releases) and use the same tested versions for the rehearsal and production. Make any dependency upgrades in a separate change so a new failure can be traced.

## On the masjid PC now

Leave the running installation in place. Record whether admin and both TVs work, the Windows and Node versions, and the most recent verified backup path. On the server, these PowerShell commands only read status and version information.

```powershell
node --version
npm.cmd --version
Get-ScheduledTask -TaskName 'Jaami Masjid Display Service', 'Jaami Masjid Display Watchdog' -ErrorAction SilentlyContinue |
  Select-Object TaskName, State
(Invoke-WebRequest -UseBasicParsing 'http://localhost:3000/api/state' -TimeoutSec 10).StatusCode
```

The watchdog task may be absent on older builds. Check both physical TVs as well as localhost. If the previous crash is still listed in Windows Event Viewer under **Windows Logs → Application**, record the faulting application and module names, exception code and time. Keep private backups and credential files on your own storage.

## When a tested replacement ZIP is available

1. **Rehearse first.** On a spare PC or isolated Windows VM with matching architecture, use a private copy of the current installation and database. Confirm a successful upgrade and a full rollback using the exact proposed ZIP. Record the Node, npm and Windows versions, commit and ZIP checksum.
2. **Schedule downtime.** Save all admin edits. Use the installed board's supported backup workflow to get a verified pre-update snapshot, and copy it to a separate drive. Keep the existing `C:\JaamiMasjidBoard` folder and have the rehearsed restore procedure handy.
3. **Run the approved package.** Extract the ZIP to a separate folder, such as `C:\JaamiMasjidBoard-Update`. Right-click **UPGRADE-WINDOWS.cmd** inside the extracted folder, choose **Run as administrator**, and wait for **Upgrade completed successfully**. Save the printed backup path.
4. **Check the real board.** Sign in with the existing credentials. Check your notices, schedules, media and settings. Open Main and Community on their TVs. Check a notice preview, poster thumbnails and the expected donation QR. If Mayyit is enabled, verify a test delivery through the agreed test setup. Confirm the service and watchdog after a planned reboot.
5. **Recover if needed.** If the update fails or existing data is missing, save the error and snapshot path. Use the rehearsed rollback procedure in administrator PowerShell, including the previous Windows task and permissions setup. Check both TVs and admin again. Keep the newer data copy if anyone edited content after the backup.

For the installer details and the file recovery commands, see [UPDATE-EXISTING-WINDOWS-SERVER.txt](../UPDATE-EXISTING-WINDOWS-SERVER.txt).
