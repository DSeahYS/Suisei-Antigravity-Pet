# Suisei Antigravity Pet

An offline-first Windows desktop companion for Google Antigravity featuring Hoshimachi Suisei pixel animations. It sits on your desktop without stealing window focus, reads Antigravity agent lifecycle hooks over localhost loopback, and switches between 37 full-body and chibi animations based on what the agent is doing.

![Suisei Antigravity Pet Showcase](docs/images/showcase.png)

## Features

* **Live context and emotion bubbles.** `scripts/hook-bridge.mjs` inspects Antigravity `SessionStart`, `PreInvocation`, `PreToolUse`, `PostToolUse`, and `Stop` events to distinguish reading, searching, planning, coding, running builds or tests, errors, background agents, and user prompts.
* **37 bundled animations.** Includes 22 full-body Idol Showdown poses and multi-frame strips plus 15 chibi HoloCure and 7TV animated GIFs (`Mixed (By Mood)`, `Chibi Only`, or `Full-Body Only`).
* **Respects Quit and Task Manager.** Clicking `Quit` in the right-click menu or ending `SuiseiPet.exe` in Task Manager prevents hooks from relaunching the pet until you start `SuiseiPet.exe` or run `.\build.ps1 -Launch` again.
* **Offline at runtime.** `SuiseiPet.exe` binds only to `127.0.0.1:47831` with a per-launch 32-character token stored in `%USERPROFILE%\.suisei-pet\http-bridge.json`. It makes zero outbound network requests and installs zero global keyboard or mouse hooks (`WH_KEYBOARD_LL` is omitted).
* **Window controls.** Uses `WS_EX_TOOLWINDOW` to stay out of `Alt+Tab`, supports `Win + Alt + P` visibility toggling, auto-walks along the bottom work area, snaps to screen edges, and hides during true D3D fullscreen apps or presentation mode without false-triggering on Windows Focus Assist (`QUNS_BUSY`).

## Requirements

* Windows 10 or Windows 11 with built-in `.NET Framework 4.x` (`csc.exe`).
* Node.js 18 or newer (`node` in `PATH`) for `scripts/hook-bridge.mjs`.

## Setup

1. Clone the repository and enter the directory:
   ```powershell
   git clone https://github.com/DSeahYS/Suisei-Antigravity-Pet.git
   cd Suisei-Antigravity-Pet
   ```
2. Compile `app\SuiseiPet.exe`, register the `SuiseiPetLauncher` task, sync the Antigravity plugin folder, and launch Suisei:
   ```powershell
   .\build.ps1 -Launch
   ```
3. Reload Antigravity (`Ctrl+Shift+P`, then `Developer: Reload Window`) if a chat session is already open so the `suisei-pet-sync` hooks load.

## Controls

* **Toggle visibility.** Press `Win + Alt + P`.
* **Move or edge-peek.** Drag Suisei with the left mouse button.
* **Settings menu.** Right-click Suisei to switch `Animation Style` (`Mixed (By Mood)`, `Chibi Only`, `Full-Body Only`), trigger `Next Animation`, adjust scale (`0.6x` to `2.0x`), toggle `Auto Walk`, `Always on Top`, or `Hide on Fullscreen`, change `Bubble Mode`, reset position, or `Quit`.
* **Re-fetch animations (optional).** Run `.\build.ps1 -FetchAnimations -Launch` to re-download and regenerate `assets\animations\`.
* **Custom sprite import (optional).** Run `.\build.ps1 -CustomSpritePath path\to\sprite.png -Launch` to strip a solid background from a custom PNG into `assets\suisei-sprite.png`.

## How it works

```text
Antigravity IDE ──hooks.json──▶ node ./scripts/hook-bridge.mjs ──▶ POST 127.0.0.1:47831/state
                                                                          │
                                                    SuiseiPet.exe (WPF overlay & animation loop)
```

* `SuiseiPet.exe` is compiled locally from `app\SuiseiPet.cs` and stores user preferences in `%LOCALAPPDATA%\SuiseiPet\config.json` plus its ephemeral local IPC token in `%USERPROFILE%\.suisei-pet\http-bridge.json`.
* `build.ps1` mirrors the plugin into `%USERPROFILE%\.gemini\config\plugins\suisei-pet` as a real directory because Antigravity's Language Server skips Windows directory junctions.

## Uninstall

1. Right-click Suisei and click `Quit`.
2. Unregister the on-demand scheduled task and remove plugin/config files:
   ```powershell
   Unregister-ScheduledTask -TaskName SuiseiPetLauncher -Confirm:$false
   Remove-Item "$env:USERPROFILE\.gemini\config\plugins\suisei-pet" -Recurse -Force -ErrorAction SilentlyContinue
   Remove-Item "$env:USERPROFILE\.suisei-pet" -Recurse -Force -ErrorAction SilentlyContinue
   Remove-Item "$env:LOCALAPPDATA\SuiseiPet" -Recurse -Force -ErrorAction SilentlyContinue
   ```
3. Delete your cloned `Suisei-Antigravity-Pet` folder.

## Credits and licensing

* **Base architecture and hook pattern.** Derived from MIT-licensed Antigravity Pet ([LICENSE](LICENSE)).
* **Idol Showdown (Besto Game Team).** Base standing sprite (`assets/suisei-sprite.png` / `is_idle.png`, submitted from [Pixiv #107966184](https://www.pixiv.net/en/artworks/107966184)), 21 full-body combat and stage poses (`is_*`), and `chibi_plush.png`, sourced via [Mizuumi Wiki](https://wiki.gbl.gg/w/Idol_Showdown/Hoshimachi_Suisei).
* **HoloCure (Kay Yu and team).** Six animated chibi idle and run loops across Default, Outfit 1, and Outfit 2 (`chibi_default_*`, `chibi_o1_*`, `chibi_o2_*`), sourced via [HoloCure Wiki](https://holocure.fandom.com/wiki/Hoshimachi_Suisei).
* **7TV community emotes.** Eight animated chibi reaction GIFs fetched from 7TV:
  * [SuiDance](https://7tv.app/emotes/01G6RF2DGR000C5DHX3RQKTM1C) (`chibi_dance.gif`), uploaded by `induratize`
  * [suiPls](https://7tv.app/emotes/01M4YWWAZYY2EREHRZKQF14359) (`chibi_pls.gif`), uploaded by `HardTlmes`
  * [SuiBounce](https://7tv.app/emotes/01FSG4A15R0001Z3WXBKV36FK5) (`chibi_bounce.gif`), uploaded by `bac0n`
  * [suiChop](https://7tv.app/emotes/01GZGNBRQR000AV6PHYMKWYX43) (`chibi_chop.gif`), uploaded by `fapfapnaprepeat_`
  * [suiJAM](https://7tv.app/emotes/01GGQ572WG0009T7VBR63NKMDJ) (`chibi_jam.gif`), uploaded by `azamachi`
  * [SuiVibe](https://7tv.app/emotes/01GYV2T4Q0000EW6AGPE8ZJ61P) (`chibi_vibe.gif`), uploaded by `gomi_____________________`
  * [suiWavyYay](https://7tv.app/emotes/01G4H7VRB0000487MWX9F941DQ) (`chibi_yay.gif`), uploaded by `Reynith`
  * [suiseiPat](https://7tv.app/emotes/01FJGFGHKG0005ZW4QCZF2KH4M) (`chibi_pat.gif`), uploaded by `VulpesHD`
* **Rights.** Hoshimachi Suisei is copyright Cover Corp (Hololive Production). All fan sprites and emotes belong to their respective artists and fangame creators, and are bundled here strictly for non-commercial personal use.
