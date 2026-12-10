# JimJimGear

A smart gear upgrade evaluation, automatic equipping, loot-rolling, and vendor quality-of-life addon tailored for **World of Warcraft: Forever** (`Interface: 16001` / `camelot`).

## Features

- **Automatic 3-Tree Spec Detection for WoW Forever**
  - Reads your spent talent points across all 3 classic talent trees for all 9 classes (27 specs) via `C_Traits` / talent tabs and automatically activates the matching stat weights.
  - Updates live when you allocate or respec talents (`TRAIT_CONFIG_UPDATED` / `PLAYER_TALENT_UPDATE`).
  - Run `/jjg spec` anytime to see the exact point breakdown across all 3 trees, active PvE/PvP mode, and weapon rules.
  - Bear tanks in `Feral Combat` (or hybrid builds) can override to `Druid: Guardian` or any spec via **Override specialization** in `/jjg`.

- **Purpose-Built WoW Forever PvE & PvP Stat Weights**
  - Dedicated **PvE** and **PvP** weight tables for every class and spec, calibrated to WoW Forever's unified rating conversions (`10 Hit Rating = 1%`, `14 Crit Rating = 1%`, `10 Expertise Rating = 1%`), Armor Penetration, Spell Penetration / Piercing, and Bonus Healing → 1/3 Spell Damage.
  - **PvP Mode** (`/jjg pvp`, `/jjg pve`, `/jjg mode pve|pvp`, or checkbox in `/jjg` → **Evaluation**) prioritizes Stamina (15 HP/Stam above 20 with no Resilience), burst stats, lower player Hit caps, and Spell Penetration / Piercing—and clearly labels tooltips as `JimJimGear (PvP) score`.
  - Proper **stat-stick scoring**: Hunters evaluate ranged weapons by DPS + stats and melee weapons (including 2H staves/polearms and quivers/ammo pouches) by stats; Warriors and Rogues evaluate ranged slots by stats instead of raw bow/gun DPS.

- **Fishing Pole & Locked-Slot Protection**
  - Completely skips weapon upgrade checks, chat spam, and weapon swaps while a fishing pole is equipped in your main hand (even if a bag scan triggers from looting non-weapon items, closing a vendor, or leveling up).
  - Marks fishing poles as unusable combat gear so JimJimGear will never equip a fishing pole from your bags or roll Need on one.
  - Protects locked 2-handers from being unequipped by off-hand swaps, and moves locked-slot notices to verbosity `2` (`details`) to keep chat clean.

- **Accurate Tooltip & Loot Parsing**
  - School-specific spell damage (Nature, Shadow, Fire, Frost, Arcane, Holy) is only credited to matching classes/specs—physical classes like Rogues will never get phantom score from spell/nature damage or `"when hit by ..."` proc lines.
  - Ignores other players' loot and roll chatter in `CHAT_MSG_LOOT` instead of scanning bags on every party/raid loot message.
  - Normalizes `%` and Rating tooltip lines onto the same scale.

- **Quality-of-Life Automation (All Optional)**
  - Automatic gear equipping (with out-of-combat queueing, BoE bind confirmation controls, and gear slot locking).
  - Group loot rolling with functional 1H-vs-2H filtering (`Never auto-need` option included).
  - Automatic grey-item selling (with exclusions, Shift-to-skip, and upgrade protection) and vendor/guild repairing.
  - Optional quest auto-accept / auto-turn-in and party invite auto-accept.
  - Completely isolated `JimJimGearDB` per-character SavedVariables and `JimJimGear*` globals/frames.

## Installation

1. Download the latest `JimJimGear-v1.0.0.zip` from the [Releases](https://github.com/ZyrtecJ/JimJimGear/releases) page (or install via WoWUp using this repository URL).
2. Extract the **`JimJimGear`** folder into your WoW Forever AddOns directory:
   ```text
   <World of Warcraft>\_forever_\Interface\AddOns\JimJimGear\
   ```
   *(Make sure `JimJimGear.toc` is directly inside `Interface\AddOns\JimJimGear\`.)*
3. Launch WoW Forever and enable **JimJimGear** in the AddOns list.

## Slash Commands

| Command | Description |
| --- | --- |
| `/jjg` (or `/jimjimgear`, `/jjgear`) | Open the JimJimGear options menu |
| `/jjg help` | Print command-line help in chat |
| `/jjg scan` | Manually scan all bags for gear upgrades |
| `/jjg spec` | Show detected class/spec, 3-tree talent point breakdown, PvE/PvP mode, and weapon rules |
| `/jjg pvp [on\|off]` / `/jjg pve` / `/jjg mode [pve\|pvp]` | Switch between PvE and PvP stat weights |
| `/jjg [enable\|disable\|toggle]` | Toggle automatic gear equipping |
| `/jjg override [on\|off]` / `/jjg overridespec [Class]: [Spec]` | Override detected specialization |
| `/jjg roll [on\|off]` / `/jjg neverneed [on\|off]` | Configure automatic group loot rolling |
| `/jjg bind [on\|off]` | Toggle automatic soul-binding confirmation |
| `/jjg tooltip [show\|hide]` / `/jjg reasons [show\|hide]` | Toggle score and won't-equip reasons in item tooltips |
| `/jjg sell [on\|off]` / `/jjg repair [on\|off]` | Toggle automatic grey selling and repairing |
| `/jjg verbosity [0\|1\|2\|3]` | Set chat verbosity (`0` errors, `1` info, `2` details, `3` debug) |

## Credits & Licensing

- Derived from **AutoGear** (originally authored by *Synthetikaryote* and *BujuArena*), heavily reworked and rebalanced for **World of Warcraft: Forever** as **JimJimGear** by *JimJim*.
- Includes **TaintLess** by *foxlit* (Townlong Yak).
- Licensed under **Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International** (see [LICENSE.md](LICENSE.md)).
