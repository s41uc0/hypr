# Shared controls

`import "controls"` in a file of the shell. Raised means press, sunken means type, an arrow block
means choose. Every control is square, has a hover state, shows a focus ring once a key is used, takes
the focus when clicked, and has `enabled: false`. Controls never change their own value: bind it and
apply the signal. Try them all: `qs ipc call gallery toggle` (`../Gallery.qml`, also the examples).

Keys: Enter and Space press. Arrows a control does not use walk on through the panel. `Theme.qml` has
the colours, spacing (`xs s m l xl xxl` = 4 6 10 16 26 42), sizes and timings; no hex colours elsewhere.

## Panel (`../Panel.qml`, the plan's BarPanel)

As before (`anchorName`, `open`, `centered`, `padding`, `background`, `frame`, children, `dismissed`,
`opened`, `focusFirst()`, `takeFocus()`, `reveal(item)`), plus:

- `open` = pinned: keyboard, focus grab, Escape and outside clicks give `dismissed`.
- `hoverable: true`: a hover card while the pointer is on the bar item with the same name (needs a
  `BarSlot` there). No keyboard, no grab. Opens after `Theme.hoverOpen`, closes after `Theme.hoverClose`;
  none while any panel is pinned.
- `pinned` (= `open`) chooses between the card's and the full content; `shown` is true for either;
  `hovering` is the card. `implicitWidth/Height` may differ between the two.
- `onPinRequested: Xstate.open = true` is required with `hoverable`: emitted by a click on the card's
  empty space, `pin()`, and a Dropdown opened in the card. Call `pin()` from a section expander;
  a switch in a card just switches.
- `opened` fires only when pinned. Data a card needs: refresh in `onShownChanged`. Scanning and other
  costly things: `onPinnedChanged`, not `onVisibleChanged`.
- A panel must not declare properties named `pinned shown hovering hoverable asCard blocked wanted
  slotLeft dropdowns`, or functions `pin place takeKeyboard addDropdown removeDropdown closePopups`.

## BarSlot

`BarSlot { name: "net" }` as a child of a bar item (it fills it). Registers the position, so the panel
opens under it also from a key or IPC, and reports hover. The item's click keeps toggling the state
(`Net.panelOpen = !Net.panelOpen`). `BarAnchor.set(name, x)` in a click handler is still fine.

## Controls

**Btn** `text`, `icon`, `trailingIcon` (Icons paths), `iconFilled`, `lit`, `tone`, `square` (lone icon),
`padding`; `clicked`, `secondary` (Delete, right click). 34 high.

**IconBtn** flat: `icon`, `filled`, `iconSize`, `tone`, `hoverTone`, `lit`; `clicked`, `secondary`.
26x30. For mute, media, close, drag handles.

**NumberField** `value`, `from` (0), `to` (100), `step` (5), `prefix`, `suffix`, `zeroDim`, `digits`;
`committed(int v)`; read `editing`, `bad`. Enter, click or a digit edits; Enter saves, Escape restores;
Up/Down (while editing) and the wheel step. Leaving saves a valid value.
`NumberField { prefix: "lower"; suffix: "%"; value: ch.duck; zeroDim: true; onCommitted: v => set(v) }`

**TextField** `value` (what it shows), `text` (what is in it), `prefix`, `placeholder`, `password`,
`maxLength`, `valid` (e.g. `text.trim() !== ""`), `holdsEscape`; `committed(text)` (Enter or leaving,
when changed; never on leaving a password), `accepted(text)` (Enter), `cancelled()` (Escape on an
unchanged text; consumed only with `holdsEscape`); `focusInput()`, `clear()`. Set `width` or
`Layout.fillWidth` (200 by default).

**Dropdown** `items: [{ id, text, icon, iconColor, detail, group, ticked, enabled }]` (only `id`,
`text` required; same-group items must be adjacent), `current` (id: ticked and shown), `label` and
`icon` (override, e.g. "Add channel"), `iconColor`, `lineColor` (3px state line), `listWidth`,
`keepOpen`, `leading` (items before the label); `picked(id, item)`; `open()`, `close()`, `opened`,
`query`. Typing filters; Escape closes only the list. The list is a `PopupWindow`; `Panel` adds it to
its focus grab. In a window that is not a Panel, add `dropdown.popup` to that window's grab.

**Switch** `text` (what it switches), `checked`; `toggled`.

**Segmented** `model` (strings or `{ id, text, icon, trailingIcon, enabled }`), `current`, `fill` (equal
widths, give it a width); `picked(id)`; `focusCurrent()` (e.g. in `onOpened`). Also for tabs.

**VolumeSlider** `value`, `to` (`Theme.volumeMax`; 1 for no tick), `gain` (effective = value * gain;
`1 - AudioState.gainOf(ch) / 100`), `peak` (`PwNodePeakMonitor.peak` as it is), `muted`, `step`;
`moved(v)`, `muteToggled`. Snaps to 100%, also from the keys and wheel. Left/Right step, M mutes. For
Delete or Shift+Up/Down add `Keys.onPressed` on the instance (set `e.accepted`). Give it a width.

**ListRow** `text`, `detail`, `icon`, `iconColor`, `textColor`, `detailColor`, `lit` (connected, bold),
`heading`, `indent` (16), `action` + `confirm` ("forget"), children go at the right end; `clicked`,
`secondary` (the action). Give it `Layout.fillWidth: true`.

**Badge** `count` (hidden at 0), `color`; position it over an icon.

**DangerButton** `icon` (trash), `text`, `question` ("Remove?"), `tone`; `confirmed`; `armed`, `press()`.
The second click counts after 500 ms; disarms after 3 s or when pointer or focus leaves. It grows when
armed: anchor it on the right.

## Helpers

**Icon** `path`, `size`, `color`, `stroke`, `filled`. **Icons** (singleton): the paths
(`Icons.cast`, `Icons.trash`, `Icons.volume(v, muted)`, ...); add new ones there.
**Nav** (singleton): `activate(e)` (Enter/Space), `ringed(item)`, `step(item, forward)`, `reveal(item)`.
**FocusRing**: put in a custom focusable item. A custom text editor sets
`property Item editorField: <its frame>` on the TextInput, so a press elsewhere takes the focus away.

`PanelButton`, `PanelRow` and `PanelLabel` still work; ported panels use these controls instead
(`PanelLabel` stays fine for plain text).
