# Dual Clock for Omarchy

A fork of Omarchy's built-in `omarchy.clock` bar widget (`clonedFrom: "omarchy.clock"`) that displays two stacked times in the bar — your current location's timezone on top and your system timezone on the bottom — while reusing the shared date on the left whenever both timezones fall on the same calendar day.

## Features

- **Shared-date stacked bar layout:** When both timezones are on the same day, displays the date once at standard bar size beside the two stacked times (current location on top, system timezone below). When the days differ across timezones, stacks full date + time on both lines.
- **Automatic current-location detection:** Uses Omarchy's built-in `tzupdate -p` (with `https://geo.omarchy.org/` fallback) and refreshes on network connectivity changes, wake/resync, `omarchy.clock refresh`, and periodically.
- **Live system timezone tracking:** Reads the active timezone via `timedatectl` + `date`, so changing the system timezone via `omarchy-menu-timezone` updates both the bar and the calendar's `today` highlight immediately without restarting `omarchy-shell`.
- **Timezone Settings footer:** Adds a pinned `Timezone Settings…` footer button at the bottom of the calendar popup (or press `z`) that opens `omarchy-menu-timezone`.

## Installation

Replaces `omarchy.clock` in-place while preserving your existing bar position and clock settings:

```bash
omarchy plugin add https://github.com/thejestersmask/omarchy-clock.git --enable --yes
```

## Optional Settings

```bash
# Pin a manual location timezone (e.g. while on a VPN exit node)
omarchy bar set thejestersmask.clock locationTimezone "America/Santiago"

# Return to automatic location detection
omarchy bar set thejestersmask.clock locationTimezone ""

# Hide timezone abbreviations beside the stacked times
omarchy bar set thejestersmask.clock showTimezoneAbbr false --json
```

## Testing & Validation

```bash
node --test tests/model.test.mjs
omarchy plugin validate ~/.config/omarchy/plugins/thejestersmask.clock
```

## License

[MIT](LICENSE)
