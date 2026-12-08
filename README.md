# Simple Gear Compare

Simple Gear Compare (SGC) adds weighted gear comparisons to World of Warcraft: Forever. It requires [Forever Leveling BiS](https://www.curseforge.com/wow/addons/forever-leveling-bis) (FLB) with API v5. The upgrade markers are inspired by Polestar.

## Using the addon

- Left-click or right-click the minimap icon to choose a mode and the tracked FLB specialization. **Leveling** uses your character's current level. **Raid** uses level 60 and is the default. Drag the icon to move it.
- Gear tooltips show the tracked specialization, slot BiS rank when available, weighted score, and score difference. Equipped items show their score without a difference. Unusable weapon types are skipped. Poor-quality items and weapons outside the selected weapon setup omit the rank.
- Green arrows mark upgrades in bags and quest rewards, including items above your current level if your class can equip them. For melee DPS specializations, blue arrows mark items that qualify as upgrades after the armor adjustment.
- The quest reward with the highest vendor value gets a coin marker.
- `/gc tooltip` and `/gc arrows` toggle those displays. `/gc check [item link]` prints the tracked specialization, scoring mode, and comparison values. Shift-click an item to insert its link.
- In Baganator or BagSmith, select the **Simple Gear Compare** corner widget if your bag layout offers a widget selector.

## Scoring

SGC uses FLB's `ScoreItem` for tooltip totals and `GetGain` for score differences and green arrows. This includes procs and weapon speed when FLB evaluates them. For class-eligible gear without an FLB gain result, SGC falls back to comparing FLB item scores against equipped gear.

For the blue arrow, 100 total armor (base plus bonus) is valued at 4 points of the specialization's relevant Strength or Agility. SGC subtracts any armor value already included in the FLB score before adding the adjustment. The adjustment is skipped when FLB compares against a saved gear set whose armor difference is unavailable through the public API.

## Compatibility

SGC replaces FLB's extra item tooltip block with its own and defaults FLB's **Character Info** panel to off on first setup. You can re-enable that panel in FLB settings, and your choice is saved.

SGC hides FLB and Polestar overlays on supported quest reward screens. Polestar's automatic reward selection still works. Turning off SGC arrows restores the original bag markers. Bag integration includes Baganator, BagSmith, Bagnon, Bagnonium, and EllesmereUIBags.
