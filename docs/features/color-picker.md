# Color Picker

Pick a colour anywhere on screen, keep a history of them with favourites and groups, convert and
name colours, read the main colours out of an image, and ask a model for a palette. Eight launcher
commands, one Settings pane, and an opt-in menu bar item, all in `Features/ColorPicker/`.

## Invariants

- **Nothing runs while it is idle.** `ColorPickerCoordinator` is built at launch, but its history
  file (`ColorHistoryStore`) and the name table (`ColorNameTable.bundled()`) are `lazy`: a launch
  that never touches a colour reads neither. No timer, no observer and no status item exist unless
  Settings › Color Picker › Show in Menu Bar is on, and turning it off removes the item at once.
- **Picking never asks for Screen Recording.** `NSColorSampler` is the system loupe and reads the
  screen on Notchcast's behalf. The palette is hidden first, and the loupe waits out its fade, so
  the palette is never what gets picked. Esc in the loupe records and copies nothing.
- **One colour library, not two.** Every notation is `ColorFormat` and every parse is `ColorValue`
  (both in `Clipboard/Model/`), so the clipboard, the launcher's colour card and Color Picker spell
  a colour identically. The clipboard still offers only `ColorFormat.clipboardFormats`; the extra
  notations (`pickerFormats`) are Color Picker's. `ColorInput` widens parsing for Convert Color
  only (bare hex, CSS names, `lab()`, `lch()`, `oklab()`, `hwb()`, `hsv()`, `color(display-p3 …)`),
  since there the reader has said the text is a colour; clipboard detection stays as narrow as it was.
- **Colours are stored and compared in sRGB.** A wide-gamut pick is converted to sRGB and clamps
  to its edge; Display P3 and LCH are computed from it with CSS Color 4's matrices. History is
  keyed by the eight-digit hex, so two picks that round to the same stored colour are one entry.
- **Plain hex keeps alpha.** The copy-format preference applies through
  `ColorFormat.keepingAlpha(of:)`, so a translucent colour copied as Hex becomes `#RRGGBBAA`
  rather than silently opaque. The other notations state alpha whenever there is any.
- **History is capped, kept colours are not.** `ColorHistory.cap` (200) applies to plain picks
  only; a favourite or a grouped colour never ages out. A repeat pick moves to the top and keeps its
  title, star and group, except a favourite, which keeps the place it was moved to.
- **Groups are slash paths.** `Work/Calendar` is inside `Work`: renaming or deleting `Work` takes
  its children with it, and deleting a group never deletes its colours. A rename that would land on
  a group that is not moving is refused (`ColorGroups.isRenameTaken`).
- **Generate Colors exists only while AI is on**, and asks the AI feature's default model through
  `AIProviderFactory`, the route Quick AI uses. A description carried in by a deeplink or fallback
  is only typed into the field; nothing is sent until the reader presses ↵.
- **Image colours are counted on a thumbnail.** `ImageColorScanner` decodes the Finder selection
  straight to a 256-pixel thumbnail with ImageIO, off the main actor, and hands the RGBA bytes to
  `DominantColors`, a pure median cut. A full-size photo never lands in memory.

## Commands

| Command                          | Does                                                                         |
| -------------------------------- | ---------------------------------------------------------------------------- |
| Pick Color                       | the loupe; copies in the chosen format, saves to history, reports in a HUD   |
| Organize Colors                  | the history: favourites, then each group, then plain history (`.colors`)     |
| Favorite Colors                  | the same screen filtered to favourites                                       |
| Convert Color                    | the field is a colour; one row per notation (`.convertColor`)                |
| Color Names                      | the 30 closest names, one per name across lists (`.colorNames`)              |
| Extract Color from Selected Image | the Finder selection's main colours with their share (`.extractedColors`)   |
| Color Wheel                      | the system colour panel; the colour it holds when closed is copied and saved |
| Generate Colors                  | the field is a description; ↵ asks the default model (`.generateColors`)     |

Every list screen is `ColorList` on `PaletteTable` beside `ColorDetailPane`. ↵ copies and ⌘↵
pastes into the app the palette covered; ⌘K adds every other notation under **Copy as**, rows the
palette's one-level menu states through `PopoverMenuItem.detail`. Organize Colors adds Edit Title
(⌘E), favourites (⇧⌘F, and Move Favorite Up/Down), a multi-selection (Select, Select All, Clear,
and copying the selection as a list, JSON, CSS classes or CSS variables), groups (move, new, remove,
copy, rename, delete), Pick Color (⌘N), Delete (⌃X) and Delete All (⌃⇧X). Every delete confirms
through `DialogController`, and titles and group names are asked for with its one-line text prompt.

Convert Color lists the notation last copied first, for the rest of the launch. Color Names with an
empty field names the latest pick. Generate Colors shows its colours only while the field still
holds the description that produced them; an edited description waits for its own ↵.

## Names

`Resources/ColorNames.tsv` is generated by `node Scripts/gen-color-names.js <color-namer package>`
from the color-namer npm package (MIT): its Basic, CSS (HTML), X11, ROYGBIV and Name That Color
lists. Name That Color is Chirag Mehta's list under CC BY 2.5, and needs crediting alongside the
package. Pantone is left out: its names are trademarks. `ColorNameTable` loads the file once and
stores each entry's Oklab coordinates, so a lookup is one pass of Euclidean distances in Oklab,
well under a millisecond, cheap enough to run on every keystroke.

## Settings

Settings › Color Picker holds the commands, **Color Format** (the notation every copy uses, shown
with a sample), **Show Color Name After Picking** (adds the closest name to the HUD), and **Show in
Menu Bar**, off by default. The menu bar item lists Pick Color, up to nine favourites (⌘1–⌘9) and
nine recent colours, rebuilt each time the menu opens; holding ⌥ turns a recent colour into its
Delete row. All three settings have `SettingsFileKey`s under `colorPicker.` and travel in backups.

## What was left out

- **The AI chat tools** (contrast, colour scales, palette formatting for a chat): Notchcast's chat
  has no tool surface for a feature to add to.
- **Organize Colors' copy-or-paste preference**: ↵ copies and ⌘↵ pastes on every Color Picker screen.
- **Color Names' "names per group" and "sort by platform" options**: the screen lists one row per
  name by distance, with the list each comes from as the row's tag.
- **"Close the launcher before picking"**: the palette always hides, since the loupe would
  otherwise pick it.
