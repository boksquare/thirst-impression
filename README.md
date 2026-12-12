# Thirst Impression

WoW: Forever addon for mages. Rate the customers who buy your water and portals; ratings are shared between addon users.

## Features

- Detects paid sales: money traded plus conjured food/water, or a Portal cast while the payer is in your party. Capital cities only by default.
- Chat prompt with a **[Rate]** link after each sale.
- 1–5 stars and an optional note (200 characters). One editable review per mage per customer.
- Warning popup when a customer rated under 3 stars joins your party or trades you.
- **Customers** tab: search and sort everyone rated.
- **To rate** tab: sales you haven't rated yet.
- Per-character stats: customers, ports, water, gold.
- Minimap button. Works with One For All and other button collectors.

Mages only.

## Install

- **CurseForge:** search *Thirst Impression*.
- **Manual:** extract the [latest release](https://github.com/boksquare/thirst-impression/releases) zip into `Interface\AddOns`.

## Commands

| Command | |
|---|---|
| `/ti` | Open the window |
| `/ti rate <name>` | Rate or view a player |
| `/ti stats` | Show your stats |
| `/ti minimap` | Show or hide the minimap button |
| `/ti anywhere` | Toggle detection outside capitals |
| `/ti debug` | Diagnostics |
| `/ti sim <name>` | Fake a sale (for testing) |

## Sharing

Addons can't use the internet. Reviews sync in-game between online addon users over a hidden channel, plus guild, party and whispers. A review sent by its author always wins over relayed copies. If the channel is taken over, the addon moves to a backup.

## Limits

- Addons can't see who clicked a portal, so a port only counts when the payer was in your party when you cast it.
- Horde and Alliance ratings are separate: addon data can't cross factions.
- The hidden channel uses one chat channel slot.

## Contributing

Issues and pull requests welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE). Bundled libraries keep their own licenses in `Libs/`.
