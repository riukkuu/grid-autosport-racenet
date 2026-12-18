# GRID Autosport RaceNet Emulator

[Русская версия](README.ru.md)

A local replacement for the shut-down **RaceNet / EgoNet** service of **GRID Autosport** (Steam, PC). It brings back **RaceNet → Challenges** with the weekly Discipline Challenges and medals, so the game can award the **Badge of Honour** achievement (`EarnDisciplineChallengePlatinum` — earn a platinum medal in a RaceNet challenge).

The server runs on your own PC at `127.0.0.1` and answers the game's original HTTPS requests with the same binary payload format the Codemasters servers used. It is built on the open-source [Berleis/egonet-revival](https://github.com/Berleis/egonet-revival) server; the GRID Autosport payloads, leaderboard data and medal targets were reconstructed from packet captures of the real service ([ssor0/egonet-server](https://github.com/ssor0/egonet-server)).

## Features

- **RaceNet → Challenges** works again: one weekly event with six disciplines (Touring, Endurance, Open Wheel, Tuner, Street, Drift).
- **Original medal thresholds** from the last live week (7 October 2025) — nothing is made easier by default.
- The game awards the medal itself, so the **Badge of Honour** achievement unlocks normally in Steam.
- Results are stored locally (SQLite + JSON); the leaderboard shows your best run next to the captured real top-20 of that week.
- One-script install and one-script restore. The original game executables are backed up before patching.
- No accounts and no external servers — everything stays on your machine.

## Requirements

- Windows x64.
- **GRID Autosport** (Steam, appid `255220`) installed.
- **ASP.NET Core Runtime 10.0** — the server is framework-dependent: [dotnet.microsoft.com/download/dotnet/10.0](https://dotnet.microsoft.com/download/dotnet/10.0). Check with `dotnet --list-runtimes`.
- Administrator rights only for `install-grid-autosport-mod.cmd` and `restore-grid-autosport.cmd` (hosts file and certificate store).
- Ports **80** and **443** free on `127.0.0.1`.

## Install

1. Download the ZIP from the **Releases** page (or clone this repository) and extract it anywhere.
2. Double-click **`run-server.cmd`**. A console window opens and stays open while you play — wait for `Now listening on: https://localhost:443`.
3. Double-click **`install-grid-autosport-mod.cmd`** and accept the UAC prompt. The game folder is found automatically through the Steam registry and `libraryfolders.vdf`; to override it: `install-grid-autosport-mod.cmd [server] [game path]`.
4. Wait for `Done. Open GRID Autosport and enter RaceNet > Challenges.`
5. Start GRID Autosport and open **RaceNet → Challenges**.

The installer does four things:

- adds four Codemasters hostnames to `C:\Windows\System32\drivers\etc\hosts` pointing to `127.0.0.1`;
- installs the local root certificate (`server\certs\codemasters-local-root-ca.cer`) into **Trusted Root Certification Authorities**;
- replaces the embedded Codemasters root CA inside `GRIDAutosport.exe` and `GRIDAutosport_avx.exe` with the local one (originals are kept as `*.racenet-original.bak`);
- checks `https://prod.egonet.codemasters.com/health` through the local server.

## How it works

| Component | Role |
|---|---|
| `run-server.cmd` | Starts `server\RaceNetShowdown.Server.exe`, the local RaceNet server on `http://127.0.0.1:80` and `https://127.0.0.1:443`. |
| `install-grid-autosport-mod.cmd` + `.ps1` | Redirects hosts, trusts the local CA, patches the two game executables. The `.cmd` is a thin launcher for double-click; the logic lives in the `.ps1` next to it. |
| `restore-grid-autosport.cmd` + `.ps1` | Restores the executables from backups and removes the hosts entries. |
| `server\appsettings.json` | Server configuration: ports, hostnames, SQLite store, `GridAutosportTargetScale`. |
| `server\certs\` | Local root CA and the `prod.egonet.codemasters.com` server certificate. Kept in the repository so the patched game keeps trusting the server. |
| `server\data\` | Runtime state: `grid-autosport.db` (sessions/profiles) and `grid-autosport-state.json` (your best results). |

When the game opens the Challenges screen it calls `RaceNetDisciplineChallenge.GetEvent`; the server answers with the weekly event (id `799`, races `5083`–`5088`) and the medal targets. A finished run arrives as `PostScore`; the server compares it with the targets, stores the best result and returns the medal.

## Medal thresholds

Defaults are the original thresholds of the last live week. `GridAutosportTargetScale` in `server\appsettings.json` scales them: `1.0` = original, values above `1` ease them (times are multiplied, "higher is better" scores are divided). Restart the server after editing.

| Discipline | RaceNetId | Higher is better | Platinum | Gold | Silver | Bronze |
|---|---|---|---|---|---|---|
| Touring | 5083 | no | 60.046 | 62.073 | 65.699 | 71.113 |
| Endurance | 5084 | yes | 18.601 | 17.935 | 17.381 | 16.658 |
| Open Wheel | 5085 | no | 109.699 | 115.699 | 119.139 | 124.299 |
| Tuner | 5086 | no | 96.319 | 100.440 | 106.199 | 114.519 |
| Street | 5087 | no | 182.900 | 186.950 | 192.810 | 201.600 |
| Drift | 5088 | yes | 10.285 | 9.592 | 7.652 | 2.333 |

Values are exactly as the original server sent them: milliseconds for time-based races, points for "higher is better".

## Verify

- **RaceNet → Challenges** in the game shows the event and six disciplines with medal targets.
- After a run the server console logs `grid-autosport: PostScore event=799 race=... score=... -> best=... medal=...`.
- `server\data\grid-autosport-state.json` appears and contains your best result.

## Known limitations

- Only the weekly Discipline Challenges flow is emulated. Other online features of the original service (clubs, rivals, ghosts, community) are not part of this package.
- The event does not rotate: it always serves the same week (the last one captured from the live service), and its expiry is simply moved to the next Tuesday 10:00 UTC.
- Global leaderboards are static: the captured real top-20 of that week plus your own result; there are no other live players.
- The server is framework-dependent and needs ASP.NET Core Runtime 10.0 installed.
- The local root CA stays in the Windows Trusted Root store after `restore-grid-autosport.cmd`; remove it manually if you want (see below).

## Restore / uninstall

Double-click **`restore-grid-autosport.cmd`** and accept UAC. It restores both executables from `*.racenet-original.bak`, removes the hosts block and flushes DNS. The root certificate is not removed; to delete it, run as administrator:

```
certutil -delstore Root "Codemasters Online Root CA"
```

Then delete the folder. Steam → **Verify integrity of game files** also brings back the original executables.

## Troubleshooting

- A script run without administrator rights does nothing: check `elevate.log` next to the scripts, or right-click the `.cmd` → **Run as administrator**.
- **SmartScreen / "Windows protected your PC"**: the release is not code-signed, so Windows may warn about the downloaded ZIP or `RaceNetShowdown.Server.exe`. Click **More info → Run anyway**. The scripts clear the Mark-of-the-Web from the extracted files automatically; to do it manually, right-click the ZIP → **Properties → Unblock** before extracting.
- The server needs .NET 10: install ASP.NET Core Runtime 10.0 and run `run-server.cmd` again.
- Ports 80/443 busy: close whatever is using them (IIS, other web servers) or change `HttpPort` / `HttpsPort` in `server\appsettings.json`.
- `Game folder not found`: pass the path explicitly, e.g. `install-grid-autosport-mod.cmd 127.0.0.1 "D:\SteamLibrary\steamapps\common\GRID Autosport"`.

## License

This project is licensed under the **GNU General Public License v3.0**. See [LICENSE](LICENSE).

Bundled third-party components (the server runtime and libraries in `server\`) keep their own licenses.

## Credits and legal

- Server base: [Berleis/egonet-revival](https://github.com/Berleis/egonet-revival) (GRID Autosport profile added for this package).
- Packet captures and payload format: [ssor0/egonet-server](https://github.com/ssor0/egonet-server).
- GRID Autosport is a trademark of its respective owners. This project is not affiliated with or endorsed by Codemasters, Electronic Arts or Valve.
- Modifying game files and redirecting hostnames may violate the game's EULA / Steam terms; use at your own risk. The emulator does not unlock achievements directly — the game still awards them itself.
