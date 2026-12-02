# Changelog

Versions are named `X.Y.Z`: `0.x` while in beta.

## 0.6.1 (beta)

**New**
- Choose the turn-in animation: bubbles, reward rising, or off.
- Choose the accept animation: sparks, glow, or off.

**Fixes**
- Lower Blackrock Spire no longer shows as Upper.
- Turn-in bubbles come from the tracker even when it's faded or the quest's zone is minimized.
- Quest together: "quests only you have" also counts your done ones, so both sides match.
- No more error with the mouse over the ping wheel.

## 0.6.0 (beta)

**New: Quest together**
- The diary tells who you quested with and what you turned in together.
- A cheer when the whole group turns in a quest.
- Alt+click on the map shows the group where to go.
- A warning when a quest can't be taken yet (earlier quest or level).
- Quests you don't have open in the quest book as "Not taken yet", with Ask to share.

**New: Animations**
- Turning in a quest: its name turns into experience bubbles that fly into your bar, or gold coins into your bags.
- Accepting a quest: sparks fly from its window to the tracker.

**Fixes**
- Zone lines no longer vanish when the tracker's size changes.
- Fewer wrong quest item marks.

## 0.5.0 (beta)

**New: Group rolls**
- A window with everyone's roll numbers and the winner, for each item.
- The roll windows show your number, how many chose each option and who.
- Roll windows can be moved in Edit Mode.

**Map**
- The map shows only the quests you track (option).

**Fixes**
- Item comparisons no longer cover the reward tooltip.
- Minimized zones stay minimized after a dungeon.
## 0.4.2 (beta)

**New: Group plan**
- Line up several quests for the party: they're done in order, and the plan survives a reload.
- Cards tell you when a party member still needs an objective you've finished, and when they've finished one.
- Quests only you have: listed, and can all be abandoned at once.

**Quest Together**
- The group quest stays pinned on top, with a card to get back to it.
- Party portraits show their progress; those behind are greyed with a count.

**Dungeons**
- Loot value: the items you looted and what they sell for.
- Bosses your quests need are marked with a "!".
- Clicking a boss opens its own loot.
- Dire Maul and Scarlet Monastery sides are found by the door you used, with or without the Dungeon Journal.
- Bosses fought in pairs are recognized by their loot.

**Fixes**
- Quest items still needed are no longer flagged as unneeded.
- The quest menu no longer closes by itself.
- The quest book's buttons fit the page.

## 0.4.1 (beta)

**New: Quest Together**
- Optional party mode for groups who all use Questmark. Turn it on from the tracker or with `/qm group`.
- Each objective shows your party members' progress.
- When the party leader focuses a quest, the whole group is guided to it.

**Controller support (quest book)**
- The left stick scrolls; the D-pad moves between quests and pages.
- The camera stays still while the book is open.
- The selected page is now marked, and the ribbons and atlas tabs can be selected.

**Improvements**
- Atlas: islands such as Skyborn are now shown, with more consistent colors.
- Two-sided dungeons (Blackrock Spire, Stratholme, Dire Maul): all bosses are shown on entry, and the side is detected sooner.

**Fixes**
- Party members' portraits now appear correctly.

## 0.4.0 (beta)

- Diary: a page for each day you play (red ribbon in the book)
- Atlas: your quests on the map, zone by zone (green ribbon)
- Quests with the group: everyone's progress, guide the group to a quest
- Dungeon quests shown near the entrance, before going in
- Russian, Korean and Chinese games: their own letters
- Fix: Stratholme no longer ends after the first boss

## 0.3.4 (beta)

- Navigation marker on by default instead of the GPS (new players)

## 0.3.3 (beta)

- Fix: the Default navigation marker shows
- Completed quests grouped by month and year
- Quest book works with a controller

## 0.3.2 (beta)

- Share is back: in combat a message instead of an error

## 0.3.1 (beta)

- Fix: the navigation marker shows again
- Fix: Stormwind Stockade bosses on the dungeon card
- Share taken out: the game blocks it from addons
- Bigger search clear button

## 0.3.0 (beta)

- Quest book: completed quests behind a red ribbon, by day
- Completed quests show their text and rewards, the one chosen in color
- Turn-in XP in the Quests title
- Dungeon records
- Follows the next quest after a turn-in
- Job's done for the Alliance
- Navigation marker: Class icon style
- Fix: dungeon bosses made of several creatures are checked off only when all of them die

## 0.2.3 (beta)

- Navigation marker: Quest mark, Faction crest and Sword styles
- Navigation marker fades near the objective and hides in dungeons
- Quest book: Page brightness option
- Reward tooltips follow the mouse
- Bigger zone names in the tracker
- Fixes: marker blinking or showing with nothing followed, uneven zone lines

## 0.2.2 (beta)

- Quest book search (the magnifying glass by the title)
- The book opens with no quest chosen
- Ctrl-click a reward to try it on, Shift-click to link it
- Quest icons in the tracker light up under the mouse
- The book sits with the game's windows

## 0.2.1 (beta)

- Brushed paint tracker background (option)
- Navigation marker shapes, size and color
- Dungeon mark on dungeon zones in the tracker
- Following a quest opens its zone in the tracker
- Asks which tracker to keep when Questie's is on
- Dungeon card XP and gold no longer count quests
- Objective tooltip on the book's map
- Fixes: book over other windows, Share and Show map buttons, map tape, abandon animation

## 0.2.0 (beta)

- Quest GPS arrow and navigation marker
- Click a quest name to open it in the book, its icon to follow it
- Questie support
- Click a boss face for its loot (needs ForeverDungeonJournal or AtlasLoot)
- Dungeon card resets with the dungeon
- Boss faces shared with the group
- Auto accept and turn in quests (option)
- Quest levels (option)
- Quest book list font, size and colors
- Shift-click a quest in the book to link it

## 0.1.0 (beta)

First release.

- Its own objective tracker: quests by zone and recipes, with quest items and progress.
- Dungeon card: run time, bosses, deaths, experience and gold.
- Quest book on the quest log key: quest list, quest page, map, rewards, Track, Share and Abandon.
- Book animations: opening cover, page turns, a "Completed" stamp, abandoned quests turning to dust.
- Options (Options > AddOns > Questmark, or `/qm`) and Edit Mode settings.
