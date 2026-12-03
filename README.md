# SalvageSniper

**SalvageSniper** is a World of Warcraft addon (built for **WoW Forever** and **Classic Era**) designed for profitable enchanting flips—combining an Auction House sniper with customizable profit margins (0%–80%), *Arcane Salvager* Expected Value calculations, safe scroll-wheel disenchanting, fast material reselling, a per-character **Profit & RNG Dashboard** with an interactive gold profit graph, and an integrated Guide & Tips popup.

Fully bilingual (**English / French**) with automatic client detection and instant in-game switching.

## Key Features

- **Auction House Sniper & Auto Material Pricing** — Automatically refreshes enchanting material prices (dusts, essences, shards) whenever you open the Auction House (toggleable via `Auto Scan` or `/ss autoscan`), scans uncommon armor across configurable item-level brackets, and flags profitable buyouts. Adjust your target profit margin on the fly (**0%–80%**) with the **mouse scroll wheel** or `+/-` buttons.
- **Arcane Salvager EV Engine & Floating Timer HUD** — Computes accurate disenchant Expected Value (EV) tailored for *Arcane Salvager* disenchanting (after 5% AH tax), and automatically displays a **large draggable 15-minute icon & countdown HUD** at the top of your screen whenever your Salvager is active (lime → amber → pulsing red in the last 30s).
- **Essence Arbitrage (3:1)** — Automatically evaluates Lesser ↔ Greater essence conversions so you always value and sell essences in their most profitable form.
- **Safe Scroll-Wheel Disenchanting** — Dedicated **Disenchant** tab that queues eligible uncommon items from your bags and lets you disenchant safely using mouse-wheel binding, excluding non-disenchantable slots and protected items.
- **Quick Selling with Anti-Bait Protection** — Dedicated **Selling** tab to post enchanting materials in one flow with automatic undercut pricing and conservative floor-price checks to guard against suspicious bait listings.
- **Profit & RNG Dashboard (Per-Character)** — Dedicated **Dashboard** tab featuring an interactive gold profit graph (Cumulative Gold curve, Daily Profit bars, and Theoretical EV vs Real Loot comparison), RNG luck meter, per-bracket profitability, and top looted materials across Session / 7d / 14d / 30d / All-Time windows—isolated per character so alts never mix stats.
- **Dynamic Tooltips** — Hover over enchanting materials to see cached AH prices, over uncommon armor to view live Disenchant EV, or over the `EV (-5% AH)` column header for quick RNG & batch-size reminders.
- **Built-in Guide & Tips Popup** — Click the **`?`** button in the title bar (or run `/ss guide`) to open a compact, bilingual reference covering EV/RNG variance, recommended batch sizes, and profit habits.

## Profit & RNG Dashboard

Open the **Dashboard** tab (or type `/ss stats` / `/ss dashboard`, or left-click the purchase badge in the Sniper tab) to track your real flipping performance over time:

- **4 KPI Summary Cards** — Method Profit (Sniper EV + RNG variance, equal to *Net Loot − Spent* once disenchanted), Spend → Net Loot cashflow, **RNG Luck Meter** (`%` and gold delta vs theoretical EV), and Volume & average profit per item.
- **Interactive Gold Profit Graph** — Hover any column or point for full details, and switch freely between:
  - **Periods**: `Session` (live intraday curve), `7d`, `14d`, `30d`, or `All` (up to 90 days retained).
  - **Modes**: `Cumul. Gold` (cumulative profit curve), `Daily` (positive/negative net bars), and `EV vs Real` (side-by-side theoretical EV vs net disenchant loot).
- **Bottom Analytics Breakdowns** — Per-bracket (`ilvl`) profitability ranking and Top Looted Materials valued at live AH prices (`-5%` AH cut).
- **Per-Character Isolation** — Dashboard history, Sniper counters, Disenchant session, active AH listings (`Selling`), and the *Arcane Salvager* timer are saved **per character** (`SalvageSniperCharDB`) and displayed with an active character badge in the Dashboard toolbar, while scanned AH material prices and settings stay shared account-wide (`SalvageSniperDB`).
- **Reset Controls** — Click **`Reset`** in the Dashboard toolbar to reset the **current session** for the active character (session curve, session buys, and active DE session; preserves daily history), or **`Shift + Click`** to clear **all history** for the active character (session + daily history + lifetime totals) without affecting other characters or cached AH prices.

## Guide & Tips (EV, RNG & Batch Sizes)

### 1. Understanding EV & RNG
Displayed EV is a **statistical average** (75% Dust, 20% Essence, 5% Shard + *Arcane Salvager* bonus), not a guaranteed payout on any single item. Disenchant in batches to smooth out RNG variance and reliably hit your target margin.

### 2. Recommended Batch Sizes & Margins

| Bracket | Recommended Batch | Suggested Margin | Variance Profile |
| --- | --- | --- | --- |
| `ilvl 26–45` *(lvl 21–40)* | `150–300+ items` | `10–15%` | Very low variance |
| `ilvl 46–55` *(lvl 41–50)* | `100–150 items` *(~4 bags)* | `10–15%` | Best balance |
| `ilvl 56–65` *(lvl 51–60)* | `200+ items min.` | `25–30%` | High volatility |

*(You can also drop the global margin down to `0%` when targeting high-volume break-even flips.)*

### 3. Profit Habits
- **Essence Arbitrage**: Always check the **Conversion** panel (`1 Greater <-> 3 Lesser`) before listing your essences—converting at the right time regularly adds **+4% to +10% net** profit.
- **Anti-Bait Refresh**: Refresh material prices right before posting your auctions to keep undercut calculations accurate and catch bait listings.

## Slash Commands

| Command | Description |
| --- | --- |
| `/ss` (or `/salvagesniper`) | Toggle the main SalvageSniper window |
| `/ss guide` (or `/ss tips`) | Toggle the built-in Guide & Tips popup (EV, RNG & batch sizes) |
| `/ss de` | Open directly on the **Disenchant** tab |
| `/ss sell` | Open directly on the **Selling** tab |
| `/ss scan` / `/ss start` / `/ss stop` | Scan material prices, start, or stop the AH sniper |
| `/ss autoscan [on\|off]` | Toggle automatic material price refresh whenever the AH opens |
| `/ss timer [reset]` | Start (15:00) or stop the *Arcane Salvager* timer |
| `/ss hud [on\|off]` | Show or hide the large floating *Arcane Salvager* timer HUD at the top of the screen |
| `/ss tooltip [on\|off]` | Toggle AH price tooltips on enchanting materials |
| `/ss detooltip [on\|off]` | Toggle Disenchant EV tooltips on uncommon armor |
| `/ss lang [en\|fr]` | Switch addon language between English and French |
| `/ss minimap` | Show or hide the minimap button |
| `/ss stats` / `/ss dashboard` / `/ss bilan` | Open the **Dashboard** tab (profit graph & RNG luck); `/ss stats` also prints a chat summary |
| `/ss resetstats [all]` / `/ss resetde` | Reset Sniper purchase stats or active Disenchant session |
| `/ss reset` | Reset window and minimap button position |
| `/ss help` | List all available commands in chat |

## Installation

1. Install via the **CurseForge** app, or extract the release `.zip` into your WoW `Interface\AddOns\` directory (e.g. `_classic_era_\Interface\AddOns\` or your WoW Forever `Interface\AddOns\` folder).
2. Ensure the folder is named `SalvageSniper` and contains `SalvageSniper.toc`.
3. Launch the game and type `/ss` to open the interface.
