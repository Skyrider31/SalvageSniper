# SalvageSniper

**SalvageSniper** is a World of Warcraft Classic Era addon designed for profitable enchanting flips—combining an Auction House sniper with customizable profit margins, *Arcane Salvager* Expected Value calculations, safe scroll-wheel disenchanting, and fast material reselling.

Fully bilingual (**English / French**) with automatic client detection and instant in-game switching.

## Key Features

- **Auction House Sniper** — Continuously scans uncommon armor across configurable item-level brackets and flags profitable buyouts against live material prices. Adjust your target profit margin on the fly (5%–80%) with the **mouse scroll wheel**.
- **Arcane Salvager EV Engine** — Computes accurate disenchant Expected Value (EV) tailored for *Arcane Salvager* disenchanting, complete with an automatic 15-minute Salvager buff timer.
- **Essence Arbitrage** — Automatically evaluates Lesser ↔ Greater essence conversions (3:1) so you always value and sell essences in their most profitable form.
- **Safe Scroll-Wheel Disenchanting** — Dedicated **Disenchant** tab that queues eligible uncommon items from your bags and lets you disenchant safely using mouse-wheel binding, excluding non-disenchantable slots and protected items.
- **Quick Selling with Anti-Bait Protection** — Dedicated **Selling** tab to post enchanting materials in one flow with automatic undercut pricing and conservative floor-price checks to guard against suspicious bait listings.
- **Dynamic Tooltips** — Hover over enchanting materials to see cached AH prices, or over uncommon armor to view live Disenchant EV and estimated profit margin.

## Slash Commands

| Command | Description |
| --- | --- |
| `/ss` (or `/salvagesniper`) | Toggle the main SalvageSniper window |
| `/ss de` | Open directly on the **Disenchant** tab |
| `/ss sell` | Open directly on the **Selling** tab |
| `/ss scan` / `/ss start` / `/ss stop` | Scan material prices, start, or stop the AH sniper |
| `/ss timer [reset]` | Start (15:00) or stop the *Arcane Salvager* timer |
| `/ss tooltip [on\|off]` | Toggle AH price tooltips on enchanting materials |
| `/ss detooltip [on\|off]` | Toggle Disenchant EV tooltips on uncommon armor |
| `/ss lang [en\|fr]` | Switch addon language between English and French |
| `/ss minimap` | Show or hide the minimap button |
| `/ss stats` / `/ss resetstats [all]` | Display or reset session/lifetime statistics |
| `/ss reset` | Reset window and minimap button position |
| `/ss help` | List all available commands in chat |

## Installation

1. Install via the **CurseForge** app, or extract the release `.zip` into your `World of Warcraft\_classic_era_\Interface\AddOns\` directory.
2. Ensure the folder is named `SalvageSniper` and contains `SalvageSniper.toc`.
3. Launch the game and type `/ss` to open the interface.
