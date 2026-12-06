# Zedu Desktop style guide

This guide is the single source of truth for how Zedu Desktop looks. Every value here is exact. If a screen needs a value that isn't listed, add it to this guide in the same PR, with a reason. Don't invent one in the widget.

The measurements come from the reference screenshots of a mature desktop chat client in `tests/reference_images/`. All of them were taken at 100% scaling (1 logical px = 1 screen px) and measured pixel by pixel. The screenshots stay local: only the anonymised SVG redraws (`reference_0N.svg`) are committed. Zedu keeps its own brand colours (`AppPalette`). We copy the **metrics**: sizes, spacing, density and hierarchy, not the branding.

> **Status:** target spec. Most values are not implemented yet. The [gap table](#gap-analysis-december-2026) lists where today's app differs. New UI must follow this guide. Existing UI moves to it ticket by ticket (see [Migration](#migration)).

---

## 1. Rules

1. **Logical pixels only.** Every number in this guide is in Flutter logical px at text scale 1.0 and app zoom 100%.
2. **Use tokens, never literals.** Colours come from `AppPalette` (`context.colors`). Sizes, spacing, radii and text styles come from the tokens in sections 2 to 5. A raw number in a widget (`fontSize: 13`, `EdgeInsets.all(10)`) fails review, unless it is a one-off geometry value with a comment explaining why.
3. **Spacing is on the 4 px grid.** Only the values in [Spacing](#3-spacing) are allowed. Odd values such as 6, 7, 10 or 14 are not.
4. **Three font weights:** Lato 400 (Regular), 700 (Bold) and 900 (Black), matching the references.
   - Every weight the guide uses must be bundled under `assets/fonts/Lato/` and declared in `pubspec.yaml`. Today Lato Black (900) is missing; add `Lato-Black.ttf`, which is licensed under the SIL OFL like the rest of Lato.
   - Never use a weight that isn't bundled. Flutter substitutes the nearest one, so the result can't be predicted.
   - `w500` and `w600` are not part of the guide.
   - If a new style really needs another weight, add both the font file and the token in the same PR.
5. **One body size.** Readable content (messages, list rows, menus, form fields) is 15 px. Secondary text is 13 px, and metadata is 12 px.
6. **Rows have fixed heights.** List rows, menu items and tabs use the heights in [Components](#6-components) for elements Zedu already has. They don't grow from padding plus line height.
7. **Style only, never features.** The guide sets how existing UI looks: font size, weight, line height, spacing, padding, margins, gaps, sizes, radii, shapes, borders and colours. It never adds, removes or restructures features, screens, flows, content or copy. Examples it does not cover: new tabs, new dialogs, moving Settings into a modal, grouping messages, changing what a row shows, or rewording text. Those need their own product tickets. Where the references show a feature Zedu doesn't have, the guide ignores it.
8. **Check by screenshot.** A UI PR attaches a screenshot at 100% scaling of the changed screen beside the matching reference (see [Verification](#8-verification)).

---

## 2. Typography

Font family: **Lato** for all UI text. Roboto and PoetsenOne are not used in new UI.

| Token | Size | Weight | Line height | Use |
|---|---|---|---|---|
| `title.dialog` | 22 | 900 | 28 | Dialog and modal titles ("Preferences") |
| `title.view` | 18 | 900 | 24 | Conversation header title, page headers ("Direct messages") |
| `title.section` | 15 | 700 | 22 | Settings section headings, card titles |
| `body` | 15 | 400 | 22 | Message text, list rows, menu items, inputs, sidebar items |
| `body.strong` | 15 | 700 | 22 | Sender names, unread sidebar items, active nav item, button labels |
| `secondary` | 13 | 400 | 18 | Tabs, search box text, list dates, helper text, hints |
| `secondary.strong` | 13 | 700 | 18 | Date divider pill, small button labels, selected tab |
| `meta` | 12 | 400 | 16 | Message timestamps, "(edited)", character counts |
| `badge` | 12 | 700 | 16 | Unread count badges |
| `rail` | 11 | 700 | 14 | Labels under the left rail icons |

Measured evidence:
- Body: x-height 8 px and cap height 11 px give Lato 15.
- Timestamps: digits 8 px tall, which is 12 px.
- Tabs: cap 9 px, which is 13 px.
- View title: x-height 10 px, which is 18 px.
- Dialog title: cap 15 px, which is 22 px.
- Rail labels: cap 8 px, which is 11 px.

Letter spacing is always 0.

The view and dialog titles use Lato Black (900), because the reference titles are visibly heavier than its 700 sender names.

Colour for text:
- Primary text: `textPrimary`.
- Secondary text, timestamps and previews: `textSecondary` at 70% opacity.
- Placeholders and hints: `textHint`.
- On the purple sidebar:
  - Read items: `onPrimary` at 70%.
  - Unread and selected items: `onPrimary` at 100%, in `body.strong`.

---

## 3. Spacing

Allowed values: **0, 2, 4, 8, 12, 16, 20, 24, 28, 32, 40, 48**.

| Token | Value | Typical use |
|---|---|---|
| `space.2` | 2 | Gap between stacked badge and icon |
| `space.4` | 4 | Icon-to-label in the rail, gap between reaction pills |
| `space.8` | 8 | Avatar-to-text, name-to-timestamp, sidebar row inset, divider margins |
| `space.12` | 12 | Button horizontal padding, composer text padding |
| `space.16` | 16 | List and sidebar horizontal padding, card padding |
| `space.20` | 20 | Message list horizontal padding, composer outer margin |
| `space.24` | 24 | Menu item horizontal padding |
| `space.28` | 28 | Dialog padding |
| `space.32` | 32 | Gap between settings sections |
| `space.40`, `space.48` | 40, 48 | Empty-state spacing |

---

## 4. Radii

| Token | Value | Use |
|---|---|---|
| `radius.4` | 4 | 20 px avatars, checkboxes, tooltips |
| `radius.6` | 6 | Sidebar rows, search box, settings nav items, 24 px avatars |
| `radius.8` | 8 | Buttons, inputs, composer, cards, menus, 36 px avatars |
| `radius.12` | 12 | Dialogs, reaction pills (24 px tall) |
| `radius.pill` | height ÷ 2 | Badges, date divider pill |

Avatars are **rounded squares**, not circles: 36 px uses radius 8, 24 px uses 6, and 20 px uses 4.

---

## 5. Sizes

| Token | Value | Use |
|---|---|---|
| `icon.16` | 16 | Inline icons: tab icons, row trailing icons, close button glyph |
| `icon.20` | 20 | Sidebar row icons, composer toolbar icons, rail icons |
| `avatar.16` | 16 | Sidebar DM rows |
| `avatar.20` | 20 | Autocomplete rows |
| `avatar.24` | 24 | Conversation header (DM) |
| `avatar.36` | 36 | Messages, DM list rows |
| `hit.28` | 28 | Minimum icon-button box (toolbar, row actions) |
| `hit.36` | 36 | Rail item tile, buttons, inputs |

---

## 6. Components

All measurements below are taken from the references.

### 6.1 Window chrome

Out of scope for this guide. The window chrome stays as it is today:

- **Native title bar.** Zedu keeps the operating system's own title bar and window controls. Don't replace it with a custom, frameless one.
- **App top bar.** It stays as implemented: 44 px tall, background `sidebar`, with the Zedu logo, the workspace switcher dropdown and the search box (28 px tall, radius 6, 18 px icon, 13 px text).
- **Workspace switcher (top bar).** A raised pill, `hit.28` tall, radius 6: `onPrimary` fill at 12% (20% on hover or while open), a 1 px `onPrimary` 12% border and a 1 px drop shadow. Inside, 4 px padding, a 20 px workspace tile (radius 4, initial on `accent`), 8 px gap, the current workspace's name in `secondary.strong` `onPrimary` (cut short past 200 px), 4 px gap, then a 16 px down chevron at 80%. Clicking it opens the workspace menu (6.8): the current workspace as the header block, "Switch workspace" in `meta`, one 44 px row per workspace with a check on the current one, then "Add a new organization".
- **Workspace switching.** It stays in that top bar dropdown. Don't add a separate column of workspace icons. The references have one (the far-left strip of workspace tiles), but we don't copy it.

The rest of this guide starts below the app top bar.

### 6.2 Left rail

This is the navigation rail (Home, DMs, People and so on). It is the only rail: there is no second column of workspace icons.

Measured from Slack's Windows app at 100% scale.

- Width **70** (69 plus a 1 px right border), background `sidebar`.
- Item:
  - **36×36** tile, radius 6, with a `icon.20` glyph centred in it.
  - Label in `rail` (11/700), 4 px below the tile, centred.
  - Item pitch is **68 px** (top of one tile to the next). The first tile sits 13 px below the rail's top.
- Selected item: tile filled with `onPrimary` at 20% (or `primary` on light surfaces), and the label at 100% opacity. Unselected labels are 80%.
- Badge: `badge` style at 10 px, 18 tall, min width 18, horizontal padding 5, fill `accent`, with a 2 px `sidebar` ring. It overhangs the tile's top-right corner by 6 px. DMs shows how many conversations have something unread.
- Bottom group (notifications, settings; there is no inbox): **36 px circles** filled with `onPrimary` at 10% (20% when open), on a **52 px** pitch, separated from the top group by flexible space. The profile avatar below them is 36 px, radius 8, 20 px above the rail's bottom.

### 6.3 Sidebar

Slack is the reference here. The values below were measured from Slack's Windows app at 1024×768 and 100% scale.

- Default width **320** (resizable 220 to 480). Background `sidebar`. Right edge is a 1 px `divider` at 30% opacity.
- Header row (workspace name):
  - Height 48, padding 16 left and 12 right.
  - Name in `title.view` (18/900), with a 16 px chevron 4 px after it.
  - The compose button draws an 18 px glyph (`edit_note` at size 22), 13 px from the sidebar's right edge.
- Every row has a **28 px height**, an 8 px inset from the sidebar edges, and radius 6. Rows follow each other with no gap, so they repeat every 28 px.
  - Order, top to bottom: the Threads row, Channels, Direct messages. There is no People section; people are on the rail.
  - Link row (Threads): laid out like a section header (16 px icon box, label at 40 px) in `body` at 70%, bold and 100% with a count badge when there is something unseen, filled with `primary` when its view is open.
  - "View all" button, as on Zedu's web app: 30 tall, 8 px inset from the sidebar edges and 4 px below the last row, radius 8, a 1 px border in `onPrimary` at 15%, no icon. The label in `body` at 90% starts 8 px inside the border, and a 16 px `>` sits 4 px from its right edge. Hover fills it with `onPrimary` at 10%.
  - Section header row ("Channels", "Direct messages"):
    - 10 px above the row (Slack's 27 px from the last row's text to the label).
    - Layout: 8 px left padding, a 16 px icon box, 8 px gap, then the label in `body` (15/400) at 70%. The label starts 40 px from the sidebar edge.
    - Open sections show their own icon: Channels a 14 px rounded square holding a `#`, Direct messages a chat bubble. A collapsed section shows a right caret instead, and hovering a section that can collapse shows a down caret.
    - Trailing actions ("…", "new message") sit in `hit.28` boxes, so the row stays 28 px.
  - Channel row:
    - Layout: 23 px left padding (`sidebarRowLead`), an 18 px icon box (`sidebarIconBox`) holding an 18 px `#` or lock glyph, 7 px gap (`sidebarIconGap`), then the name in `body`.
    - The glyph ink is 14 px wide, starting 33 px from the sidebar edge, and the name starts at **56 px**, 9 px after the ink.
    - The trailing badge has 6 px right padding.
  - DM row: the same as a channel row, with an `avatar.16` (radius 4) centred in the icon box. Zedu's existing presence dot is 6 px and overlaps the avatar's bottom-right.
  - Each section ends with a "View all" button: "View all channels" opens the channel directory and "View all DMs" the DMs tab. Creating a channel is in the Channels "…" menu.
- Opening things: picking a channel, a DM or Threads opens it on the right and leaves this sidebar as it is, as in Slack. Only the rail switches the sidebar.
- States:
  - Read: `onPrimary` 70%, regular.
  - Unread: `onPrimary` 100%, bold.
  - Selected: row filled with `primary` (white text, bold).
  - Hover: `onPrimary` at 10%.
- Unread badge: 18 tall, radius 9, `badge` style, fill `accent` (or `error` for mentions), min width 18, horizontal padding 6.

### 6.4 Conversation header

This covers the header Zedu has today: one row, with no tabs added.

- Height **48**, horizontal padding 20, and a 1 px `divider` below.
- Title in `title.view` (18/900), with its `#` glyph in the same style. In DMs, the existing avatar is `avatar.24`, 8 px before the name.
- Right-side controls (Start Buzz, member count, overflow) sit 4 px apart:
  - Start Buzz: an icon-only `hit.28` button with an `icon.20` in `textPrimary` and a tooltip, like Slack's huddle button.
  - Member count: `secondary.strong`, with an `icon.16`.
  - Overflow menu: a `hit.28` icon button.
- Tabs: wherever Zedu shows tabs (for example in Settings or dialogs), the tab row is 38 px tall. Each tab has 16 px between tabs, a label in `secondary` (13), and an `icon.16` 6 px before the label if it has one. The active tab's label is `secondary.strong`, with a **2 px** `primary` underline.

### 6.5 Message list

Slack is the reference here, as in 6.3.

- Horizontal padding **20**. The list has no vertical gap between messages; spacing comes from each message's own padding.
- **Message**:
  - Padding 4 top and 4 bottom.
  - `avatar.36` (radius 8) at the left, 5 px below the top of the content.
  - The content column starts **8 px** after the avatar, at 20 + 36 + 8 = **64 px** from the list edge.
- First line: the sender in `body.strong` (15/700), **8 px** gap, then the timestamp in `meta` (12) at 70%. Their baselines align. The name's ink starts level with the avatar's top.
- Body: `body` (15/400, line height 22), 2 px under the name line.
- **Grouping** (channels and DMs): a message from the same sender, on the same day and less than 5 minutes after the one before, is a follow-up. It shows no avatar and no name line; its time appears in the avatar column, in `meta` at 10 px without AM/PM, on hover only. A date divider, the unread line or a system notice ends a group.
- Hover: row background `textPrimary` at 4%. The message actions (add reaction where the view has reactions, save, "…") sit in a floating toolbar: `background` fill, elevation 1, radius 6, a 1 px `divider` border and 2 px padding, 8 px from the row's right edge and overlapping the row's top by 8 px. It shows on hover only, and stays while its menu is open. Right-click or long press on the row opens the same "…" menu. A follow-up that was edited shows `(edited)` under its text.
- Mentions: Zedu already highlights them. The highlight has fill `#FFF5D1` (warning tint), radius 4 and horizontal padding 2, with text in `body.strong`.
- **Reactions**:
  - Placement: in a row 4 px under the body, with 4 px between pills.
  - Each pill: height **24**, radius 12, horizontal padding 8. It holds a 16 px emoji, a 4 px gap and the count in `badge` (12/700).
  - Default: fill `textPrimary` at 5%, no border.
  - Reacted by me: fill `primaryBg`, 1 px `primary` border, count in `primary`.
  - The existing add-reaction button uses the same pill size, icon only.
- **Date divider**:
  - Every day in a channel or DM starts with one: a 1 px `divider` line across the full width of the message area (past the list's side padding), with a centred pill: height **30**, fully rounded, horizontal padding 16, `secondary.strong` (13/700) in `textPrimary`, `background` fill and a 1 px `divider` border.
  - Label: `Today`, `Yesterday`, then the weekday and full date (`Wednesday, October 28`), with the year only outside the current year.
  - Spacing: 8 px above the pill and 4 px below it, which puts the next sender's name about 45 px below the pill's top, as in Slack.
  - Pinned day: while the reader is inside a day whose divider has scrolled off the top, the same pill floats 8 px below the top of the message list, centred, with elevation 1. It hides while the day's own divider is in view and while the jump-to-unread bar is showing.
- **System notice** ("joined the channel"): `secondary` (13) in `textSecondary`, aligned with the content column (64 px).
- **Replies row** (a channel message with a thread):
  - 4 px under the body: the latest repliers' `avatar.24` (at most 4, 4 px apart), 8 px, then `N replies` in `secondary.strong` (13/700) and `mention` (Slack's link blue). Row height 28.
  - Hover underlines the count and adds `Last reply 3 hours ago` in `secondary`, `textSecondary`, 8 px after it. The whole row opens the thread.
  - The hover toolbar gains "Reply in thread" (a speech bubble) before save.
  - While its thread is open, the message row is tinted `mentionHighlightBg` at 40% (Slack's pale yellow).
- **Thread panel**:
  - Sits to the right of the channel, **300** wide, `background` fill. A soft shadow (`textPrimary` at 8%, 16 px blur, 2 px left) sets it apart instead of a border line.
  - When the chat area is narrower than 700, the thread takes the whole chat area instead, as Slack does in a narrow window.
  - Header: height 48 like the conversation header, no bottom border. `Thread` in `title.view` at 16 px from the left; the close button (`hit.28`, `icon.20`) 12 px from the right.
  - Messages: 16 px side padding, 12 px above the parent. The parent and replies use the channel message row, with the day in each time (`Today at 5:59 PM`, `Sep 28 at 5:59 PM`) and the same grouping rules.
  - Between the parent and the replies: `N replies` in `secondary` and `textSecondary`, then 8 px and a 1 px `divider` rule to the right edge, 2 px above and below.
  - Composer: the 6.6 composer, placeholder `Reply…`.

### 6.6 Composer

Slack is the reference here, as in 6.3.

- Outer margin **20** left, right and bottom.
- Box: radius 8, 1 px border `borderOutline`. On focus the border is 1 px `primary`. Fill white.
- Sizes for the composer's existing parts. This applies to every composer Zedu has (channel, DM, new message) without changing which parts each one shows:
  - Text field first: `body` (15), padding 12 horizontal and 12 vertical, so the placeholder sits 15 px below the box's top and the box is 80 px tall with one line.
  - Bottom action row: height 40, horizontal padding 8, `hit.28` buttons with `icon.20`, 4 px apart, in Slack's order: `+` (more actions), Aa (formatting), emoji, @, then the send button at the right.
  - Formatting toolbar row: hidden until the Aa button turns it on. When shown it sits above the text field: height 36, horizontal padding 8, `hit.28` buttons with `icon.20`, 4 px apart.
  - Send button: 28×28, radius 6, `primary` fill when enabled.
- Placeholder: `Message <name>`, in `body` and `textPrimary` at 70% (Slack's placeholder is darker than `textHint`). No keyboard hint in the placeholder.

### 6.7 DM list view

- Header: height 48, horizontal padding 16, title in `title.view`.
- Filter box: height **26**, radius 6, 1 px border, `secondary` text, margin 0 16 8. Existing buttons beside it are `hit.28`.
- Row:
  - Height **74** for a one-line preview, or 96 when the preview takes two lines. Horizontal padding 16, with a 1 px `divider` between rows.
  - `avatar.36` (radius 8), 8 px gap, then a text column:
    - name in `body.strong`
    - preview in `body` at 70%, at most 2 lines
    - date in `secondary`, right-aligned on the name line
    - unread badge under the date

### 6.8 Menus and popovers

These are styles for the menus and popovers Zedu already has. Their contents and structure stay as they are.

- Width **320** for large popovers (such as the workspace menu) or 240 for row and context menus. Radius 8, 1 px `divider` border, shadow `0 4 12 rgba(0,0,0,0.12)`, white fill.
- Vertical padding 8. Plain text items are **28 tall** with 24 px horizontal padding, in `body` (15/400).
- Items that hold an avatar or logo tile (such as workspace entries) are 44 tall, with a 28 px tile (radius 6), a 12 px gap and the label in `body`.
- Hover: fill `primary` with `onPrimary` text. Destructive items use `error` text.
- Dividers: 1 px `divider`, with 8 px vertical margin.
- Header block (such as the current workspace): padding 16 24, a 36 px tile (radius 8), 12 px gap, the name in `body.strong` and any second line in `secondary`.
- Autocomplete and pickers:
  - Single-line rows are **32 tall** with 24 px horizontal padding: `avatar.20` (radius 4), 8 px gap, then the name in `body.strong`.
  - Two-line rows (name plus secondary line, as Zedu has today) are 48 tall: `avatar.24`, the name in `body.strong`, and the second line in `secondary` at 70%.
  - The highlighted row has a `textPrimary` 8% fill.
  - The popup fill is `background`, with 12 px top and bottom padding.

### 6.9 Buttons and inputs

| Variant | Height | Padding | Text | Fill and border |
|---|---|---|---|---|
| Primary | 36 | 0 16 | `body.strong` (15/700) | `primary` fill, `onPrimary` text |
| Secondary | 36 | 0 12 | `body.strong` | white fill, 1 px `borderOutline`, `textPrimary` text |
| Small (any) | 28 | 0 12 | `secondary.strong` (13/700) | as above |
| Icon | 28×28 | none | — | transparent, hover `textPrimary` 6% |

- All buttons use radius 8. Icons in buttons are `icon.16` with an 8 px gap before the label.
- Text inputs and selects:
  - Height **36**, radius 8, 1 px `borderOutline` (focus: 2 px `primary`), text `body` (15), horizontal padding 12.
  - Labels above the field use `title.section`, with 8 px between label and field.

### 6.10 Dialogs

Styles for Zedu's existing dialogs. Which screens are dialogs and which are pages is not part of the guide.

- Size: width **520** (standard) or **800** (wide). Max height is 85% of the window.
- Shape: radius 12, padding **28**. Scrim black at 50%.
- Header row: title in `title.dialog` (22/900) and a close button (`hit.28` holding `icon.16`, 16 px glyph), aligned to the title's cap height. 24 px gap below the header.
- Navigation lists, both inside dialogs and in the Settings sidebar as it is today:
  - Items are **28 tall** with radius 6, padding 0 8, `icon.16`, an 8 px gap and a label in `body`. Item pitch 32.
  - Section labels ("Personal", "Organization"): `secondary` at 70%.
  - Selected item: `primary` fill with `onPrimary` text.
- Settings and dialog content:
  - Section title: `title.view` (18/900).
  - Group title: `title.section` (15/700).
  - Body text: `body`. Field labels and descriptions: `secondary`.
  - Spacing: 32 px between groups, with a 1 px `divider` between them.
- Checkbox and toggle rows: 16 px box (radius 4) or the existing switch, 8 px gap, label in `body`. Row pitch 28 for single-line rows.

### 6.11 Notices and cards

- Inline notice card:
  - Shape: radius 8, padding 16, fill a tint (`primaryBg`, or the warning tint `#F4EDE4` for plan limits).
  - Content: title in `title.section`, body in `body`, then an optional primary button (36) 12 px below.
- Empty states: keep their existing layout and content.
  - Illustration: at most 80 px tall.
  - Title: `title.dialog`. Body: `body`.
  - Spacing: 16 px between blocks.
  - Buttons: standard heights (36), sized to their label, not full-width.

---

## 7. Colour usage

Colours stay Zedu's (`lib/core/theme/app_palette.dart`). Use them like this:

| Surface | Token |
|---|---|
| App top bar, left rail | `sidebar` |
| Sidebar | `sidebar` |
| Selected sidebar row, primary buttons, active tab underline (where tabs exist), focus rings | `primary` |
| Main content background | `background` |
| Dividers and the header bottom border | `divider` |
| Input and card borders | `borderOutline` |
| Unread badges | `accent` (counts) / `error` (mentions) |
| Presence | `presenceActive` / `presenceAway` |
| Status pills (active / pending / other) | `success` on `successBg` / `warning` on `warningBg` / `error` on `errorBg` |

No `Color(0x…)` literals in widgets. If a colour is missing, such as the mention highlight or the warning tint, add it to `AppPalette` in both light and dark sets first.

---

## 8. Verification

Every PR that changes UI:

1. Run the app at **100% OS scaling and zoom 100%** (Ctrl+0), with the window at about 1300×840.
2. Screenshot the changed screen and attach it to the PR next to the closest `tests/reference_images/reference_0N.svg`.
3. Check the numbers that matter: row heights, font sizes, paddings. A value within ±1 px of the guide passes. Anything else is a bug, or needs a guide change in the same PR.
4. Golden tests for changed components use the token values, not literals.

| Reference | Shows |
|---|---|
| `reference_01.svg` | DM conversation, conversation header (DM), history notice card |
| `reference_02.svg` | Channel view: header with tabs, messages, mentions, reactions, date dividers, composer, full sidebar |
| `reference_03.svg` | DM list view, navigation rail (ignore the workspace-icon strip, see 6.1) |
| `reference_04.svg` | Workspace menu |
| `reference_05.svg` | Wide settings dialog with side navigation, selects, checkboxes |
| `reference_06.svg` | New message view with the people autocomplete |

---

## Migration

The tokens are not in code yet. The plan, one ticket per step:

1. Bundle Lato Black (900). Add `AppSpacing`, `AppRadii`, `AppSizes` and the text styles from section 2 to `lib/core/theme/`, exported through `theme.dart`. Map `AppTypography` to the table in section 2. Add the missing palette entries: mention highlight and warning tint.
2. Shell: left rail (50 → 70, with labels), sidebar rows (28 px fixed height, read/unread contrast). The title bar and app top bar stay as they are (see 6.1).
3. Message list and composers.
4. Conversation header.
5. Menus, dialogs, Settings styling.
6. DM list, autocomplete, empty states.

Feature changes the references suggest are out of scope for this plan. Examples: header tabs, message grouping, a Settings modal, or one shared composer. Each needs its own product ticket.

Until a screen is migrated, don't restyle it in unrelated PRs.

---

## Gap analysis (December 2026)

These values were measured from main `bcc8f203` on Windows at 100% scaling and zoom, with a 1300×840 window. The screenshots are `tests/reference_images/zedu_0N.png`; they are local and gitignored.

| Area | Zedu today | Guide | Change |
|---|---|---|---|
| Left rail | 50 wide, 32 px tiles, 60 px pitch | 70 wide, 36 px tiles, 68 px pitch | Widen, larger tiles |
| Sidebar row pitch (channels) | **40 px** | **28 px** | Fixed 28 px rows |
| Sidebar row pitch (DMs) | 33 px | 28 px | Same as channels |
| Selected sidebar row | 3 px teal bar plus teal text, no fill | Full-row `primary` fill, white bold text | Restyle |
| Read and unread in the sidebar | All items look the same (white, regular) | Read 70%, unread 100% bold | Add contrast |
| Section headers | 15 bold, white | 15 regular, 70% | Lighter |
| Sidebar/content divider | About 4 px light band | 1 px | Thinner |
| Conversation header | 60 px | 48 px | Resize |
| Message avatar | 32 px circle | 36 px rounded square, radius 8 | Resize and reshape |
| Sender name | About 14 px bold | 15 px bold | Size |
| Distance between one-line messages | **About 100 px** (avatar top to avatar top) | About 60 px (8 + 22 + 22 + 8) | Remove the extra padding and gaps |
| Date divider | Plain 12 px "Today" on a line | 30 px pill, 13 px bold, pinned while scrolling | Restyle |
| Reaction pill | 22 px | 24 px | Resize |
| Composer | 1.5 px `primary` border all the time, 16 px margin, rows not on the size scale | 1 px border (`primary` only on focus), 20 px margin, rows 36 / field / 40 | Restyle every composer to the same sizes |
| DM list row | 63 px, 14 px name, 12 px preview, circle avatar | 74 px, 15 px name, 15 px preview, rounded-square avatar | Larger text |
| DM filter | 32 px box and 32 px buttons | 26 px box, `hit.28` buttons | Slimmer |
| Workspace menu | 56 px workspace rows, mixed text sizes | 44 px tile rows, 15 px text, menu styles from 6.8 | Restyle (same contents) |
| Settings (stays a page) | Nav text about 11 to 13 px with a 42 px pitch; content titles about 14 px | 28 px nav items with 32 px pitch, 15 px text; 18 px section titles | Restyle |
| Autocomplete row | 64 px two-line rows, 32 px circle | 48 px two-line rows, 24 px rounded square | Compact (same contents) |
| Empty states | 28 px title, 120 px illustration | 22 px title, illustration at most 80 px | Smaller (same layout) |
| Font weights | `w500`/`w600` used, but only 400 and 700 are bundled; titles are 700 | 400, 700 and 900, all bundled; titles 900 | Bundle Lato Black; replace 500/600 |
| Literal sizes | 294 `fontSize:` literals, with 13 the most common (80); 77 `Color(0x…)` literals | Tokens only | Migrate per screen |
