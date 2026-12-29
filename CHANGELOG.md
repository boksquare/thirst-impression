# Changelog

## 1.0.2
- Fixed: whispers always failed on WoW: Forever (the name was sent with a trailing "-"). The "No player named" line for offline users is now hidden, including two-word names.

## 1.0.1
- No more "No player named ... is currently playing" lines: other users are only whispered when the main channel is taken over.
- Update notice: says once per session when at least 2 other players are on a newer version.

## 1.0.0
- First release: service detection, chat rating prompt, star ratings with notes, shared reviews, low-rating warnings, browser, stats.
- Channel takeover protection: backup channels, plus sync over guild, party and whispers to known users.
- Minimap button (LibDBIcon) and LibDataBroker launcher, so button collectors like One For All list it.
- Selected tab in the main window is highlighted.
- The hidden addon channel stays after General, Trade and other channels, so /1, /2 keep their usual numbers.
- Removed the `/ti sim` and `/ti rate` commands.
- To Rate tab: unrated customers are kept so you can rate them later.
- Tabs: My Reviews, Community Reviews, To Rate.
- You can only rate customers you've served. Others open read-only.
- Sync version 2: reviews from beta versions are ignored. Everyone needs 1.0.0 to share reviews.
- Fixed: sales were missed because the trade window empties before "Trade complete." Added Classic capital map IDs. `/ti debug` shows the last trade.
