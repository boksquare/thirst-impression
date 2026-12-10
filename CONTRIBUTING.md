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

## Releasing (maintainers)

1. Bump `## Version` in `ThirstImpression.toc` and add a CHANGELOG entry.
2. Push a tag: `git tag v1.0.1 && git push origin v1.0.1`. Tags containing `beta` or `alpha` upload as beta or alpha files.
3. GitHub Actions builds the zip, attaches it to a GitHub Release, and uploads it to CurseForge (needs the `CF_API_TOKEN` secret).
