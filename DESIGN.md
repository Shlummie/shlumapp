---
name: shlumapp
description: Four tools in one iPhone folder; one dark base, one accent per tool.
colors:
  ground: "#0E1013"
  surface: "#161A1E"
  raised: "#1F242A"
  line: "#2B3239"
  text: "#F2F1EC"
  muted: "#A6ACB3"
  faint: "#737B84"
  gain: "#3ECF8E"
  loss: "#F07070"
  warning: "#F29B4B"
  remote-moss: "#A8C96B"
  remote-moss-deep: "#6F8C3F"
  checklist-amber: "#E8B04F"
  checklist-amber-deep: "#A9761F"
  math-violet: "#A196FF"
  math-violet-deep: "#6559C9"
  bot-sky: "#7DB9FF"
  bot-sky-deep: "#3F7DC4"
typography:
  folder-title:
    fontFamily: "SF Pro Rounded"
    fontSize: "Large Title (Dynamic Type)"
    fontWeight: 700
  title:
    fontFamily: "SF Pro"
    fontSize: "Title 3 (Dynamic Type)"
    fontWeight: 600
  body:
    fontFamily: "SF Pro"
    fontSize: "Body / Subheadline (Dynamic Type)"
    fontWeight: 400
  label:
    fontFamily: "SF Pro"
    fontSize: "Caption (Dynamic Type)"
    fontWeight: 400
rounded:
  control: "12px"
  card: "16px"
  folder: "34px"
  icon: "22.37% of icon size"
spacing:
  card-padding: "16px"
  min-target: "44px"
components:
  button-primary:
    backgroundColor: "{colors.remote-moss}"
    textColor: "{colors.ground}"
    rounded: "{rounded.control}"
    height: "52px"
  button-control:
    backgroundColor: "{colors.raised}"
    textColor: "{colors.text}"
    rounded: "{rounded.control}"
    height: "48px"
  button-quiet:
    backgroundColor: "{colors.raised}"
    textColor: "{colors.remote-moss}"
    rounded: "10px"
    height: "44px"
  button-danger:
    backgroundColor: "{colors.raised}"
    textColor: "{colors.loss}"
    rounded: "{rounded.control}"
    height: "48px"
  card:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.card}"
    padding: "16px"
  field:
    backgroundColor: "{colors.raised}"
    textColor: "{colors.text}"
    rounded: "{rounded.control}"
    height: "48px"
---

# Design System: shlumapp (Blend)

Source of truth in code: `App/Design/Blend.swift` (tokens, button styles, surfaces) and `App/Design/BlendComponents.swift` (shared components). This file records what was built; change the code first, then this file.

## Overview

**Creative North Star: "The open folder."** The brief: "same aesthetic for all but different screens… like a folder." The home screen is literally an open iOS folder named shlumapp with four app icons. Each tool opens full screen out of its icon (zoom transition on iOS 18+) and keeps its own navigation, but every tool is built from the same ground, cards, type and buttons. Only the accent changes, the way icons in a folder share a grid but not a color.

Operate mode throughout: these are tools used daily, often at night (TV on the couch, the bot during evening games), so the base is dark and quiet, and color is spent on meaning.

**Key characteristics:**
- One dark neutral base shared by every tool; dark appearance only.
- One accent per tool, applied through `tint` and `\.moduleAccent`, never hard-coded.
- System controls (navigation stacks, tab bars, sheets, Forms, swipe actions) dressed in Blend, not replaced.
- Money and status colors (gain, loss, warning) mean the same thing in every tool.

## Colors

A neutral graphite ground that sits between VizioControl's warm charcoal and the bot dashboard's blue-black, so both incumbents feel at home.

### Tool accents (one per tool)
- **Remote Moss** (#A8C96B, deep #6F8C3F): carried over from VizioControl; Remote tint and primary buttons.
- **Checklist Amber** (#E8B04F, deep #A9761F): Checklist tint; high-priority marks.
- **Math Violet** (#A196FF, deep #6559C9): Math tint, level segments, charts.
- **Bot Sky** (#7DB9FF, deep #3F7DC4): Bot tint. Blue on purpose, so it never reads as profit green.
- The deep partners only fill the lower half of folder icons.

### Neutral
- **Ground** (#0E1013): every screen background, edge to edge.
- **Surface** (#161A1E): cards, list rows, the folder panel.
- **Raised** (#1F242A): controls, fields, chips on a surface.
- **Line** (#2B3239): dividers and hairlines.
- **Text** (#F2F1EC), **Muted** (#A6ACB3, secondary text, 7:1 on surface), **Faint** (#737B84, decoration and large text only).

### Meaning
- **Gain** (#3ECF8E): success, connected, done. **Loss** (#F07070): errors and destructive actions. **Warning** (#F29B4B): snooze and soft alerts.

**The One Accent Rule.** A screen uses its own tool's accent and no other tool's. Cross-tool color only appears on the folder.

## Typography

**All text:** SF Pro through system text styles (Dynamic Type); SF Pro Rounded Bold only for the folder title "shlumapp". Numbers use `monospacedDigit()`.

### Hierarchy
- **Folder title** (Large Title, Rounded, Bold): the shlumapp name above the folder.
- **Screen titles**: system navigation titles (large on list-like tool homes, inline on control surfaces such as Remote and Bot).
- **Section headings** (Title 3, Semibold): `BlendSectionHeading`, with an optional Subheadline detail in Muted.
- **Body / rows** (Body, Subheadline): content; secondary lines in Muted.
- **Glances and captions** (Caption): the line under each folder icon.

**The No Eyebrow Rule.** No small label above a heading; the heading carries itself.

## Layout

- Safe areas respected; content max width about 560-760 pt, centered on wide screens.
- Folder: a 2x2 grid in a 34 pt-radius surface panel, vertically centered; 4 columns when wider than 700 pt, 1 column at accessibility text sizes.
- Tool screens: 16 pt side padding, 16 pt between cards; one card per idea, never nested.
- Portrait and landscape are both supported.

## Elevation & Depth

Tonal layering first (ground → surface → raised). Two shadows only: the folder panel (black 45%, radius 30, y 18) and folder icons (black 35%, radius 8, y 5). Cards and controls have no shadow.

## Shapes

Continuous-corner rounded rectangles everywhere: controls 12 pt, cards 16 pt, folder 34 pt, icons 22.37% of their size (the iOS icon squircle). Capsules only for small pills.

## Components

### Buttons (`.blendPrimary`, `.blendControl`, `.blendQuiet`, `.blendDanger`)
- **Primary:** accent fill, ground-colored label, 52 pt tall, full width; one per region for the main action.
- **Control:** raised fill, text label, 48 pt; keypads and equal-weight choices.
- **Quiet:** accent text on a raised chip, 44 pt; secondary inline actions.
- **Danger:** loss-colored text on raised; standby, delete, reset.
- **Pressed:** scale 0.985 (none with Reduce Motion) plus brightness or fill shift. Disabled dims to Faint / 40% accent.

### Cards and fields
- `.blendCard()`: surface fill, 16 pt radius, 16 pt padding. `.blendField()`: raised fill, 12 pt radius, 48 pt tall, accent caret.

### Navigation
- `ModuleHomeButton` (square.grid.2x2.fill, "Back to shlumapp") in the leading toolbar slot of every tool's top-level screens.
- Tools choose system structure: Math uses a tab bar, Remote a two-page pager, Checklist and Bot a navigation stack with sheets.

### Feedback
- `BlendBanner` (error, success, notice) pinned to a safe-area edge with a dismiss button; `BlendEmptyState` says what is missing and offers the action; `BlendLoadingView` for waits.

### Folder icon (signature)
- Accent-to-deep vertical gradient squircle, SF Symbol cut in ground-colored ink at 88% opacity, 1 pt white overlay rim, soft drop shadow; glance line beneath.

## Do's and Don'ts

### Do:
- **Do** read the accent from `\.moduleAccent` / `tint`; never type a tool's hex in module code.
- **Do** use system text styles, SF Symbols and 44 pt targets, and honor Reduce Motion.
- **Do** keep gain/loss/warning for meaning only.

### Don't:
- **Don't** nest cards or stack bespoke card grids where a List or Form fits.
- **Don't** add light mode, gradient text, glass decoration, or emoji as icons.
- **Don't** reuse another tool's accent inside a tool.
