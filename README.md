# osu! overlay for Omarchy

A [tosu](https://github.com/tosuapp/tosu)-driven overlay for **osu!lazer on Linux (Omarchy / Hyprland)** that draws
**above fullscreen osu**, which browser sources and tosu's in-game overlay can't do on Wayland.

![Map card](docs/card.png)

- **Map card** at the top of the screen: background, title, difficulty, star rating, BPM/CS/AR/OD/HP,
  100 / 50 / miss counts, current pp and if-FC pp, and a difficulty graph with hit markers.
- **PP list** (100% to 95%) at song select, centred between the song list and the leaderboard.
- Click-through, so it never steals input. Only talks to tosu on `127.0.0.1`.

The card layout is inspired by the BTMC-Overlay tosu counter. No BTMC files are included.
Bundled font: Baloo 2 (SIL OFL 1.1, see `plugin/fonts/OFL.txt`).

## Requirements
- Omarchy (the plugin runs inside its Quickshell shell)
- osu!lazer
- tosu for Linux, with permission to read osu's memory: `sudo setcap cap_sys_ptrace=eip /path/to/tosu`
  and set `OPEN_DASHBOARD_ON_STARTUP=false`, `ENABLE_INGAME_OVERLAY=false`, `CALCULATE_PP=true`
  in `~/.config/tosu/tosu.env`.

## Install
```bash
git clone https://github.com/kr3mil/osu-overlay && cd osu-overlay
./install.sh
omarchy plugin enable kr3mil.osu-overlay
omarchy-restart-shell
```
Code changes only load after `omarchy-restart-shell`.

### Start tosu with osu (optional)
`bin/osu-with-tosu` starts tosu if it isn't running, launches osu, and stops tosu afterwards. Point your osu
`.desktop` entry's `Exec=` at `~/.local/bin/osu-with-tosu %U`. Override locations with `OSU_BIN` and `TOSU_DIR`.

### Show or hide the card during play
`osu-overlay-play on|off`. Off means nothing is drawn while playing (lowest latency, keeps direct scanout).

## Status
Tested with osu!lazer and tosu on Omarchy. Hit counts, if-FC pp and slider breaks are fed from tosu's
`play` data; beatmap backgrounds come from tosu's `/files/beatmap/` route. Issues and PRs welcome.

MIT licensed.
