# Thirst Impression

A WoW: Forever addon that lets mages rate the customers who buy their water and portals. Ratings are shared with every mage who runs the addon.

## Features

- **Service detection.** A sale counts when the customer pays you by trade and either receives conjured food/water or is in your party when you cast a Portal. Free water and free ports are ignored. By default detection only runs in capital cities.
- **Rating prompt.** Once the sale is done (trade finished, or the customer left your party), a clickable **[Rate]** link appears in chat. You won't be prompted for customers you've already rated.
- **Ratings and notes.** Give 1–5 stars and an optional note of up to 200 characters. Each mage gets one review per customer and can edit or delete it later. Reviews are listed oldest first, with the mage's name on each.
- **Low-rating warning.** If a customer averaging under 3 stars joins your party or opens a trade with you, you get a popup with their latest note and a line in chat.
- **Browser.** A searchable list of every rated customer, sortable by name, rating, number of reviews or date.
- **To rate list.** Every sale you haven't rated yet is saved to the *To rate* tab in `/ti`, so a prompt lost in busy chat isn't lost for good. Left-click a customer to rate them (which removes them from the list), or right-click to remove them without rating. `/ti` opens on this tab whenever someone is waiting.
- **Stats.** Customers served, ports, water sales and gold earned, tracked per character.

The addon only runs on mages.

## Install

- **CurseForge:** search for *Thirst Impression*.
- **Manual:** download the latest release zip and extract it into the `Interface\AddOns` folder of your WoW: Forever install. You should end up with `AddOns\ThirstImpression\ThirstImpression.toc`. If you use GitHub's *Download ZIP* instead, rename the extracted folder to `ThirstImpression`. That copy has no minimap button, because LibDBIcon is only added to release zips.

## Commands

| Command | Does |
|---|---|
| `/ti` | Open the browser (also in the addon compartment menu) |
| `/ti rate <name>` | Rate or view a player |
| `/ti stats` | Print your stats |
| `/ti minimap` | Show or hide the minimap button (One For All and other button collectors pick it up) |
| `/ti anywhere` | Toggle detection outside capital cities (also in Settings → AddOns) |
| `/ti debug` | Print map ID, channel status and data counts |
| `/ti sim <name>` | Fake a finished sale to test the prompt |

## How sharing works

WoW addons can't access the internet. Reviews travel between players over a hidden in-game chat channel (`ThirstImpression`). You only receive a review when you and another addon user are online at the same time. After that, it's saved locally and you pass it on to others.

Any user can relay reviews, but a review its author sends directly always wins. If someone relays a changed copy of your review, your client corrects it.

Reviews also sync over guild and party chat, and by hidden whispers to addon users you've already synced with. If someone takes over the channel (sets a password, kicks or bans), the addon moves to a backup channel (`ThirstImpression2` to `5`). Users who end up on different channels still sync by whisper.

## Known limits

- The game doesn't tell addons who clicked a portal. A "port" means someone paid you by trade while in your party, and you cast a Portal before they left.
- The hidden channel takes up one of your chat channel slots.
- Coverage builds over time and depends on how many mages use the addon.

## Testing in-game

1. Run `/ti debug`. In a capital it should show `capital true`, and the channel should show a number rather than `not joined`.
2. Run `/ti sim Test`. Click **[Rate]**, save a rating, and check that it appears in `/ti`.
3. With two accounts running the addon, save a review on one and check that it appears on the other.
4. Rate an alt below 3 stars, then invite it or trade with it. The warning popup should appear.
5. Sell water and a port for real, and check that the prompt appears once each.

If the capital check fails, send the map ID from `/ti debug` in an issue.

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE). Bundled libraries (Ace3, LibDeflate) keep their own licenses in `Libs/`.
