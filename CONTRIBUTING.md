# Contributing

1. Fork the repo, then make a branch.
2. Keep changes small and focused, and keep in-game text short.
3. Run the checks:
   ```bash
   luacheck .
   ```
   ```bash
   lua5.1 tests/run.lua && lua5.1 tests/comm.lua
   ```
4. Test in-game (see the README), then open a pull request saying what you changed and how you tested it.

## Layout

| File | Purpose |
|---|---|
| `Core.lua` | Startup, events, slash commands, settings |
| `Data.lua` | Review storage, merge rules, averages |
| `Detect.lua` | Detecting trades, portals and party changes. Capital map IDs, portal spells and conjured item IDs are listed at the top. |
| `Comm.lua` | Sync over the hidden channel |
| `UI/` | Chat link, rate window, warning popup, browser |
| `Locales/` | All user-facing text. Copy `enUS.lua` to add a language. |

## Rules

- Use only Blizzard's public addon API. No automation of gameplay, no chat spam, no paid features.
- Don't change the sync protocol without bumping `Comm.PROTOCOL` and keeping older clients working.
