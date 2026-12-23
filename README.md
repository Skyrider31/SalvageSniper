# SalvageSniper

**SalvageSniper** is a World of Warcraft addon (built for **WoW Forever** and **Classic Era**) designed for profitable enchanting flips—combining a fast Auction House sniper with combined profit margin (`0%–80%`) and flat minimum-profit filters, *Arcane Salvager* Expected Value calculations (Bank Alt friendly), optional green Weapons & Jewelry sniping, safe scroll-wheel disenchanting with FIFO batch tracking, fast material reselling with **4-layer dynamic anti-bait protection**, a dedicated **Anti-Bait Counter-Sniper** tab to snap up underpriced baits, a per-character **Profit & RNG Dashboard** with **Material Price History, 24h Hourly Best-Time Charts & Sell/Hold Advisor**, and an integrated Guide & Tips popup.

Fully bilingual (**English / French**) with automatic client detection and instant in-game switching.

## Key Features

- **Auction House Sniper, Auto Material Pricing & Neutral AH Protection** — Optional auto-open when visiting the Auction House (`Auto Open` toggle), automatic enchanting material price refresh (`Auto Scan`), **automatic Neutral AH detection** (Booty Bay / Gadgetzan / Everlook: automatically skips Auto Scan, locks your faction material prices & 30-day/24h price history against pollution, and lets you snipe Neutral gear straight against your faction AH EV `-5%`, with `Shift + Click` override if ever needed), **3-way item-type selector** (`Armor` | `Weps` | `Both`) with a **dedicated Weapon browse pass** (so profitable 75%-Essence green weapons are never truncated behind 1,500 armors, with live amber Weapon EV shown in `Weps`-only mode and automatic exclusion of non-disenchantable crafted wands/tools), **clickable column sorting** (`Item`, `ilvl`, `Buyout`, `Est. Profit`, right-click `Discount %`), and a **1-click Arcane Salvager buy button** in the title bar.
- **Combined Margin % + Minimum Profit Floor** — Type any exact global margin (**0%–80%**) or scroll/`+/-` by 5% (`Shift` for 1%), and combine it with a **minimum flat profit floor** (`Min: [0 s]`, mousewheel ±5s / `Shift` ±1s) to automatically skip low-silver flips that eat up Arcane Salvager time.
- **Arcane Salvager EV Engine & Floating Timer HUD** — Computes accurate disenchant Expected Value (EV) after the 5% AH cut with an **`Always` / `Auto` / `Off`** EV mode toggle (so Bank Alts can snipe with Salvager EV while main enchanters can track live buff state or base Classic EV; applies +1 max bound strictly to green Dust & Essence, never to Shards or Rare items). Displays a **draggable 15-minute icon & countdown HUD** at the top of your screen (lime → amber → pulsing red in the last 30s).
- **Essence Arbitrage (3:1) & Safe Scroll-Wheel Conversion Queue** — Automatically evaluates Lesser ↔ Greater essence conversions so you always value and sell essences in their most profitable form. Includes a dedicated **`Convert`** sub-tab inside **Selling** (plus a 1-click **`Convert (xN)`** button right on the arbitrage banner) powered by `SecureActionButtonTemplate` (`/use item:<id>`): scroll-wheel or click through 200+ conversions effortlessly—**works even while the Auction House window is open**, is completely **immune to bag-addon layout shifting**, pre-checks profitable arbitrages automatically, and prevents combine/split ping-pong on the same essence tier.
- **Safe Scroll-Wheel Disenchanting, Queue ETA & FIFO Batch Tracking** — Dedicated **Disenchant** tab supporting **Enchanting / Reagent bag slots** (e.g. *Enchanted Mageweave Pouch*) and open Mailbox sessions without miscounting returned auctions. Displays a **live estimated DE queue time (`3s / item`) compared against your remaining Arcane Salvager buff** (turns amber `> Salv.` when your bag queue exceeds your remaining campfire time). Matches Sniper purchase costs **per-bracket in FIFO order** so batch profit is accurate from item #1, with automatic clean batch reset after 2h idle or on a new day (while preserving full Dashboard history). Optional Rare (Blue) 100% Shard EV support included.
- **Quick Selling with Instant Undercut Cancel, 4-Layer Anti-Bait Protection & Sell/Hold Advisor** — Dedicated **Selling** tab with automatic undercut pricing, live undercut depth, scroll-wheel post/cancel with instant row removal and throttled server refresh, Enchanting bag support, live **7-day Sell Now / Hold trend & best-hour subline** (right-click any bag row to jump straight to its historical price chart), and **4-layer anti-bait protection** that automatically locks suspicious listings until manually confirmed:
  1. Static safety floor & vendor-price check.
  2. **Rolling reference price** (`≥ 15%` sudden drop detection with a bait-resistant baseline that won't get poisoned by repeated scans).
  3. **Essence conversion cross-check** (`≥ 15%` below `3× Lesser` or `Greater / 3`, guarded against inflated partner listings).
  4. **Live commodity depth wall check** (flags tiny 1–3 unit traps sitting `≥ 15%` below the real market wall behind them).
- **Anti-Bait Counter-Sniper Tab** — Dedicated **Anti-Bait** tab that continuously scans the live AH order book of all 22 enchanting materials (`All 22`, `Essences + Shards 18`, or turbo `Essences 10` every ~3s), detects bait traps and mispriced stacks sitting `≥ 15%` (configurable) below the real market volume wall, alerts you by sound, and lets you safely snap them up in 2 clicks (`StartCommoditiesPurchase` → `ConfirmCommoditiesPurchase`) with a configurable max gold budget and automatic price-jump abort protection. Locked bait rows in the **Selling** tab also expose a direct **`Snipe`** shortcut to clear the bait and unlock normal posting immediately.
- **Profit & RNG Dashboard + Real Mailbox Sales & Material Price History (Per-Character / Shared Market)** — Dedicated **Dashboard** tab featuring an interactive gold profit graph (Cumulative Gold curve, Daily Profit bars, Theoretical EV vs Real Loot comparison with aligned essence valuation, and **Material Price History** with 30-day **Trend** curves, **24-hour `00h–23h` Best-Time-to-Sell** bar charts, and a live **Sell Now / Hold** advisor), **real AH mailbox sales tracking** (automatically logs exact net gold collected from enchanting material invoices via `TakeInboxMoney`/`AutoLootMailItem` and computes your **Sale Timing Bonus** vs DE-time price), RNG luck meter, per-bracket profitability, and top looted materials (click any material row to inspect its price chart).
- **Dynamic Tooltips & Full-UI Native Coin Icons** — Uses crisp **native WoW gold, silver, and copper coin icons** consistently across every tab (Dashboard KPIs, chart Y-axis, Sniper feed, Disenchant list, Selling undercut pills & totals, Anti-Bait budget caps, title bar Salvager button, and the **SS Gather** HUD). Hover over enchanting materials to see cached AH prices, **7-day price trend, Sell/Hold signal, and peak selling hour**, or hover over uncommon armor/weapons/jewelry (and rare items) in bags, AH, the **Sniper feed**, or the **Disenchant list** to view each possible component with its **material icon**, **drop %**, **quantity range (`x1-3`, `x2-6`, `x1`)**, live Disenchant EV, and Sniper max buyout.
- **Built-in Guide & Tips Popup** — Click the **`?`** button in the title bar (or run `/ss guide`) to open a compact, bilingual reference covering EV/RNG variance, recommended batch sizes, and profit habits.
- **Optional Companion Module: `SalvageSniper_Gather`** — Bundled as an independent WoW addon (`SalvageSniper_Gather`, check/uncheck freely in your AddOns menu) for **Herbalism**, **Mining**, **Skinning**, and **Raid Buffs / Farm** (Blasted Lands buff drops, E'ko/Firewater, Dark Runes, Elementals/Essences, Orbs, etc.). Hooks into `SalvageSniper`'s fast AH material scan (with standalone scan & Auctionator price fallback) to share account-wide prices across all characters, adds AH price tooltips, and provides a compact draggable **Floating Gather HUD** (`/ssg`) showing live **Session Gold**, **`g/h`**, **Total Bag Value (`-5%` AH)**, expandable top-items list, and 1-click `H` / `M` / `S` / `B` category toggles.

## Profit & RNG Dashboard

Open the **Dashboard** tab (or type `/ss stats` / `/ss dashboard`, or left-click the purchase badge in the Sniper tab) to track your real flipping performance over time:

- **4 KPI Summary Cards** — Method Profit (Sniper EV + RNG variance, plus timing-adjusted breakdown on hover), Spend → Net Loot cashflow with **Real Mailbox Sales (`Sold`) & Sale Timing Bonus (`%` vs DE-time valuation)**, **RNG Luck Meter** (`%` and gold delta vs theoretical EV), and Volume & average profit per item.
- **Interactive Gold Profit Graph** — Hover any column or point for full details, and switch freely between:
  - **Periods**: `Session` (live intraday curve), `7d`, `14d`, `30d`, or `All` (up to 90 days retained).
  - **Modes**: `Cumul. Gold` (cumulative profit curve), `Daily` (positive/negative net bars), `EV vs Real` (side-by-side theoretical EV vs net disenchant loot), and **`Prices`** (bait-filtered 30-day material price **Trend** curve + **24-hour `00h–23h` By Hour** profile highlighting peak/current/low hours, with a live **Sell Now / Hold / Fair** advisor and `< Material >` selector).
- **Bottom Analytics Breakdowns** — Per-bracket (`ilvl`) profitability ranking and Top Looted Materials valued at live AH prices (`-5%` AH cut; click any material row to jump directly to its historical price chart).
- **Per-Character Isolation** — Dashboard history, Sniper counters, Disenchant session, active AH listings (`Selling`), and the *Arcane Salvager* timer are saved **per character** (`SalvageSniperCharDB`) and displayed with an active character badge in the Dashboard toolbar, while scanned AH material prices and settings stay shared account-wide (`SalvageSniperDB`).
- **Reset Controls** — Click **`Reset`** in the Dashboard toolbar to reset the **current session** for the active character (session curve, session buys, and active DE session; preserves daily history), or **`Shift + Click`** to clear **all history** for the active character (session + daily history + lifetime totals) without affecting other characters or cached AH prices.

## Guide & Tips (EV, RNG & Batch Sizes)

### 1. Understanding EV & RNG
Displayed EV is a **statistical average** (Armor: 75% Dust / 20% Essence / 5% Shard; Weapons: 20% Dust / 75% Essence / 5% Shard + *Arcane Salvager* bonus on green Dust & Essence), not a guaranteed payout on any single item. Disenchant in batches (~100–150+ items, especially when including weapons) to smooth out RNG variance and reliably hit your target margin.

### 2. Recommended Batch Sizes & Margins

| Bracket | Recommended Batch | Suggested Margin | Variance Profile |
| --- | --- | --- | --- |
| `ilvl 26–45` *(lvl 21–40)* | `150–300+ items` | `10–15%` | Very low variance |
| `ilvl 46–55` *(lvl 41–50)* | `100–150 items` *(~4 bags)* | `10–15%` | Best balance |
| `ilvl 56–65` *(lvl 51–60)* | `150–200+ items` | `20–30%` | High volatility (esp. weapons) |

*(You can drop the global margin down to `0%` for high-volume flips and pair it with `Min: [15 s]` to filter out tiny low-value items.)*

### 3. Profit Habits
- **Essence Arbitrage**: Always check the **Conversion** panel (`1 Greater <-> 3 Lesser`) before listing your essences—converting at the right time regularly adds **+4% to +10% net** profit.
- **Anti-Bait Protection**: Refresh material prices right before posting; if the Selling tab locks a row in amber (`Bait? (-27%)`), hover the row to compare the current AH price against your usual reference price before deciding whether to override.

## Slash Commands

| Command | Description |
| --- | --- |
| `/ss` (or `/salvagesniper`) | Toggle the main SalvageSniper window |
| `/ss guide` (or `/ss tips`) | Toggle the built-in Guide & Tips popup (EV, RNG & batch sizes) |
| `/ss de` | Open directly on the **Disenchant** tab |
| `/ss sell` | Open directly on the **Selling** tab |
| `/ss convert` (or `/ss essences`) | Open directly on the **Selling → Convert** essence conversion queue |
| `/ss antibait` (or `/ss bait`) | Open directly on the **Anti-Bait** counter-sniper tab |
| `/ss scan` / `/ss start` / `/ss stop` | Scan material prices, start, or stop the AH sniper |
| `/ss margin <0-80>` | Set global Sniper target margin percentage |
| `/ss weapons [armor\|both\|weapons]` | Switch Sniper item filter between `Armor`, `Both`, or `Weapons only` |
| `/ss salvagermode [always\|auto\|off]` | Set *Arcane Salvager* EV mode (`Always` / `Auto` / `Off`) |
| `/ss autoscan [on\|off]` | Toggle automatic material price refresh whenever the AH opens |
| `/ss autoopen [on\|off]` | Toggle automatically opening SalvageSniper when the AH opens |
| `/ss timer [reset]` | Start (15:00) or stop the *Arcane Salvager* timer |
| `/ss hud [on\|off]` | Show or hide the large floating *Arcane Salvager* timer HUD at the top of the screen |
| `/ss tooltip [on\|off]` | Toggle AH price tooltips on enchanting materials |
| `/ss detooltip [on\|off]` | Toggle Disenchant EV tooltips on eligible gear |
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
