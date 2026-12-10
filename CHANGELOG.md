# Changelog

## v1.0.1 (2026-12-09)

- **Safe Comparison-First Defaults**: Turned **OFF** all non-comparison automation by default (`Automatically equip gear`, `Automatically roll on greens and BoP blues`, `Roll on non-gear loot`, `Automatically confirm soul-binding`, `Lock specified gear slots`, and all quest/vendor/party automation).
- **Tooltips & Upgrade Suggestions ON by Default**: Enabled `Show JimJimGear score in item tooltips`, `Show won't-equip reasons in item tooltips`, `Always show score comparisons in tooltips`, and chat upgrade/loot-roll suggestions (`AllowedVerbosity = 1`) out of the box, with a one-time migration for existing `v1.0.0` profiles.
- **Safety Fix for Loot Roll Confirmations**: Guarded `CONFIRM_LOOT_ROLL` / `CONFIRM_DISENCHANT_ROLL` so JimJimGear never auto-confirms BoP loot or disenchant roll popups unless automatic loot rolling is enabled.

## v1.0.0 (2026-12-09)

- Initial release of **JimJimGear** for **World of Warcraft: Forever** (`Interface: 16001` / `camelot`), rebranded with isolated `JimJimGearDB` per-character SavedVariables, `JimJimGear*` globals/frames, and `/jjg`, `/jjgear`, and `/jimjimgear` slash commands.
- **Automatic 3-Tree Spec Detection for WoW Forever**: Detects your dominant talent tree across all 9 classes (27 specs) via `C_Traits` / talent tabs, updates live on `TRAIT_CONFIG_UPDATED` / `PLAYER_TALENT_UPDATE`, and prints the 3-tree point breakdown in `/jjg spec`.
- **Rebuilt WoW Forever PvE & PvP Stat Weights**: Added dedicated PvE and PvP weight tables for all 9 classes and all specs calibrated to Forever's unified rating conversions (`10 Hit = 1%`, `14 Crit = 1%`, `10 Expertise = 1%`), Armor Penetration, Spell Penetration / Piercing, and Forever's PvP Stamina scaling (no Resilience).
- **PvE / PvP Mode Toggle**: Added **Use PvP stat weights** in `/jjg` → **Evaluation**, slash commands (`/jjg pvp`, `/jjg pve`, `/jjg mode pve|pvp`), and a `JimJimGear (PvP) score` tooltip indicator.
- **Fishing Pole Protection**: Completely skips weapon checks, chat messages, and queued weapon swaps while a fishing pole is equipped in the main hand, and marks fishing poles as unusable combat gear so they are never equipped from bags or rolled Need on.
- **Stat Parsing & Stat-Stick Fixes**: Fixed false-positive `"hit by"` matching on proc/reflect tooltips, fixed school-specific spell damage attribution (Nature, Shadow, Fire, Frost, Arcane, Holy), anchored weapon damage matching, normalized `%` vs Rating lines, ignored item name / `"Requires..."` / greyed-out lines, and added proper stat-stick scaling for Hunters (melee + 2H + quivers) and Warriors/Rogues (ranged).
- **Bug & Performance Fixes**: Fixed dead-code 1-hander loot-roll check (`AutoGearIs1hWorthwhile`), fixed inverted 2-hander comparison message, prevented off-hand swaps from unequipping locked 2-handers, moved locked-slot spam to verbosity 2 (`details`), ignored other players' loot and roll chatter in `CHAT_MSG_LOOT`, fixed off-by-one bag slot scanning (`1..slotMax`), and removed duplicate `SavedVariables` declaration in the `.toc`.
