---
name: Tuntas
description: Sovereign omnichannel customer-service inbox; a service counter where every waiting chat holds a queue number and a chat that needs a human calls until it is opened.
colors:
  brand-green: "#0E7A5F"
  brand-green-text: "#0A6851"
  brand-green-tint: "#E6F5EF"
  brand-green-bubble: "#D6EEE5"
  called-amber: "#F59E0B"
  called-surface: "#FFFBEB"
  called-border: "#FDE68A"
  called-text: "#B45309"
  counter-ink: "#1F2933"
  ink: "#1F2933"
  ground: "#FFFFFF"
  canvas: "#FAFAFA"
  zinc-muted: "#F4F4F5"
  zinc-border: "#E4E4E7"
  zinc-border-weak: "#EFEFF1"
  zinc-border-hover: "#D4D4D8"
  zinc-dashed: "#A1A1AA"
  zinc-muted-text: "#71717A"
  zinc-secondary-text: "#5C5C65"
  error-ruby: "#E54666"
  error-ruby-text: "#CA244D"
typography:
  display:
    fontFamily: "Geist Mono, ui-monospace, SFMono-Regular, Menlo, Consolas, monospace"
    fontSize: "1.75rem"
    fontWeight: 600
    lineHeight: "2rem"
    fontFeature: "tnum"
  queue-number:
    fontFamily: "Geist Mono, ui-monospace, SFMono-Regular, Menlo, Consolas, monospace"
    fontSize: "1.125rem"
    fontWeight: 500
    lineHeight: "1.5rem"
    fontFeature: "tnum"
  headline:
    fontFamily: "Geist, -apple-system, system-ui, Segoe UI, Roboto, Arial, sans-serif"
    fontSize: "1rem"
    fontWeight: 600
    lineHeight: "1.25rem"
    letterSpacing: "-0.01em"
  title:
    fontFamily: "Geist, -apple-system, system-ui, Segoe UI, Roboto, Arial, sans-serif"
    fontSize: "0.875rem"
    fontWeight: 600
    lineHeight: "1.25rem"
  body:
    fontFamily: "Geist, -apple-system, system-ui, Segoe UI, Roboto, Arial, sans-serif"
    fontSize: "0.875rem"
    fontWeight: 400
    lineHeight: 1.6
  body-dense:
    fontFamily: "Geist, -apple-system, system-ui, Segoe UI, Roboto, Arial, sans-serif"
    fontSize: "0.8125rem"
    fontWeight: 500
    lineHeight: "1.25rem"
  label:
    fontFamily: "Geist, -apple-system, system-ui, Segoe UI, Roboto, Arial, sans-serif"
    fontSize: "0.75rem"
    fontWeight: 500
    lineHeight: "1rem"
rounded:
  md: "6px"
  lg: "8px"
  xl: "12px"
  full: "9999px"
spacing:
  1: "4px"
  2: "8px"
  3: "12px"
  4: "16px"
  6: "24px"
components:
  button-primary:
    backgroundColor: "{colors.brand-green}"
    textColor: "{colors.ground}"
    typography: "{typography.body-dense}"
    rounded: "{rounded.lg}"
    padding: "0 16px"
    height: "36px"
  button-outline:
    backgroundColor: "{colors.ground}"
    textColor: "{colors.ink}"
    rounded: "{rounded.lg}"
    padding: "0 16px"
    height: "36px"
  button-ghost:
    textColor: "{colors.ink}"
    rounded: "{rounded.lg}"
    padding: "0 12px"
    height: "32px"
  button-ghost-hover:
    backgroundColor: "{colors.zinc-muted}"
  input:
    backgroundColor: "{colors.ground}"
    textColor: "{colors.ink}"
    rounded: "{rounded.lg}"
    padding: "8px 12px"
    height: "36px"
  status-tabs-track:
    backgroundColor: "{colors.zinc-muted}"
    rounded: "{rounded.lg}"
    padding: "3px"
    height: "36px"
  status-tab-active:
    backgroundColor: "{colors.ground}"
    textColor: "{colors.ink}"
    typography: "{typography.body-dense}"
    rounded: "{rounded.md}"
  status-tab-inactive:
    textColor: "{colors.zinc-secondary-text}"
    typography: "{typography.body-dense}"
    rounded: "{rounded.md}"
  assignee-chip:
    backgroundColor: "{colors.ground}"
    textColor: "{colors.zinc-secondary-text}"
    typography: "{typography.body-dense}"
    rounded: "{rounded.lg}"
    padding: "0 12px"
    height: "32px"
  assignee-chip-active:
    backgroundColor: "{colors.zinc-muted}"
    textColor: "{colors.ink}"
  badge-outline:
    backgroundColor: "{colors.ground}"
    textColor: "{colors.ink}"
    typography: "{typography.label}"
    rounded: "{rounded.md}"
    padding: "0 6px"
    height: "22px"
  badge-muted:
    backgroundColor: "{colors.zinc-muted}"
    textColor: "{colors.ink}"
    typography: "{typography.label}"
    rounded: "{rounded.md}"
    padding: "0 6px"
    height: "22px"
  badge-unassigned:
    textColor: "{colors.zinc-secondary-text}"
    typography: "{typography.label}"
    rounded: "{rounded.md}"
    padding: "0 6px"
    height: "22px"
  queue-number-called:
    backgroundColor: "{colors.counter-ink}"
    textColor: "{colors.called-amber}"
    typography: "{typography.queue-number}"
    rounded: "{rounded.md}"
    padding: "0 4px"
  call-strip:
    backgroundColor: "{colors.called-surface}"
    textColor: "{colors.ink}"
    padding: "8px 16px"
    height: "56px"
  call-display:
    backgroundColor: "{colors.counter-ink}"
    textColor: "{colors.called-amber}"
    typography: "{typography.display}"
    rounded: "{rounded.lg}"
    padding: "4px 10px"
  handoff-card:
    backgroundColor: "{colors.ground}"
    textColor: "{colors.ink}"
    rounded: "{rounded.xl}"
    padding: "12px 16px"
  bubble-ai:
    backgroundColor: "{colors.brand-green-tint}"
    textColor: "{colors.ink}"
    typography: "{typography.body}"
    rounded: "{rounded.xl}"
  bubble-agent:
    backgroundColor: "{colors.brand-green-bubble}"
    textColor: "{colors.ink}"
    typography: "{typography.body}"
    rounded: "{rounded.xl}"
  bubble-customer:
    backgroundColor: "{colors.zinc-border-weak}"
    textColor: "{colors.ink}"
    typography: "{typography.body}"
    rounded: "{rounded.xl}"
  private-note:
    backgroundColor: "{colors.canvas}"
    textColor: "{colors.ink}"
    typography: "{typography.body}"
    rounded: "{rounded.xl}"
---

# Design System: Tuntas

## Overview

**Creative North Star: "Antrean Loket" (the service counter)**

The inbox is a service counter. Every waiting customer holds a queue number (the conversation number, `#007`), the wait is visible, and a chat that needs a human calls loudly until someone opens it. Everything around that counter is plain shadcn/ui: a white ground, zinc neutrals, one brand green, Geist type, 8px controls, one hairline shadow. The quietness is deliberate; it is what lets the one loud thing, the call, be unmissable for agents who work whole shifts with the tab in the background.

Density is that of an operations tool: 13px scanning text in lists and tabs, 14px reading text in the thread, 36px controls, rows that carry a number, a name, a wait, a one-line preview and a single status badge. Familiar beats clever. Patterns are the standard shadcn set (tabs on a muted track, outline badges, outline and solid buttons); the system's character comes from the queue column, the counter display and the called state, not from ornament.

The same tokens carry four surfaces: the agent dashboard, the settings and Tuntas AI pages, the super admin console (Administrate ERB views restyled with `sa-*` classes, light only) and the customer widget, where each inbox's own `widget_color` themes the header, primary button and customer bubbles. Dark mode works by redefining the same rgb-triplet tokens under `.dark`; components never know which mode they are in.

**Key Characteristics:**
- Queue numbers in Geist Mono as the left column of every conversation row and in the conversation header.
- Amber exists only for the called state: tinted strip, ink counter display, amber number.
- Brand green for primary actions, the Tuntas AI mark, focus rings and selection; nothing else is colored.
- Flat zinc surfaces with a single 1px/2px shadow on raised controls and cards.
- Layout that responds to its container's width, not the window's.
- Every string in English and Indonesian; dates and times in the interface language.

## Colors

A zinc-neutral shadcn palette with exactly two voices: brand green for "act here" and amber for "a customer is calling".

All colors are defined as space-separated rgb triplets in `app/javascript/dashboard/assets/scss/_next-colors.scss` (light on `:root`, dark on `.dark`) and consumed through Tailwind's `n-*` names in `theme/colors.js` (`bg-n-brand`, `text-n-called-text`, `border-n-strong`). The hex values above are the light-mode resolution; the sidecar records the dark values. The upstream `--blue-*` and `--iris-*` scales now carry the Tuntas green ramp, so legacy `n-blue-*` / `n-iris-*` utilities render green.

### Primary
- **Counter Green** (brand-green): solid fills of primary buttons ("Ambil alih"), the submit button in super admin, `accent-color` and `caret-color` on `html`, focus rings at 30% (`ring-n-brand/30`), outline of the brand outline button. Same value in dark mode.
- **Deep Counter Green** (brand-green-text, `n-blue-11`): any text or icon drawn in the brand color (links, ghost/outline brand buttons, the sparkles AI mark). It lifts to a light mint in dark mode, which is why brand text never uses `n-brand` directly.
- **Mint Tint** (brand-green-tint, `n-solid-iris` / `n-blue-3`) and **Mint Bubble** (brand-green-bubble, `n-solid-blue`): Tuntas AI reply bubbles and agent reply bubbles respectively. Text selection uses `n-blue-5`.

### Secondary
- **Call Amber** (called-amber, `n-called`): the queue number on the counter display, the bell-ring icon in a called row. Nowhere else.
- **Call Surface / Call Border / Call Text** (called-surface, called-border, called-text): the call strip's tint and bottom rule, and its "Menunggu 7:56:16 · Chat baru" line. Dark mode swaps to a brown-black surface, a dark amber border and a bright amber text.
- **Counter Ink** (counter-ink, `n-display`): the dark plate the called number sits on. In dark mode it is raised zinc (#27272A) with a 1px called-border ring so it does not vanish into the ground.

### Neutral
- **Ink** (ink, `n-slate-12`): primary text everywhere. Becomes #FAFAFA in dark mode.
- **White Ground** (ground, `n-solid-1` / `n-surface-1`): panels, cards, inputs, outline buttons, active tab.
- **Canvas** (canvas, `n-background` / `n-slate-2`): app background, the sidebar, row hover, private-note fill.
- **Zinc Muted** (zinc-muted, `n-slate-3`): tab track, active row, active assignee chip, muted badge, the identity-source note.
- **Zinc Border** (zinc-border, `n-strong`): every 1px border and input outline; the global `* { border-color }` in super admin. **Weak Border** (`n-weak`) separates list header from rows. **Hover Border** (`n-slate-7`) is the input hover outline and scrollbar thumb.
- **Dashed Zinc** (zinc-dashed, `n-slate-8`): the dashed edge of the unassigned badge and the private note.
- **Muted Text** (zinc-muted-text, `n-slate-10`): timestamps, placeholders, resolved queue numbers. **Secondary Text** (zinc-secondary-text, `n-slate-11`): channel names, counts, inactive tabs, metadata.
- **Error Ruby** (error-ruby, `n-ruby-9`) and **Error Ruby Text** (`n-ruby-11`): destructive buttons and invalid input outlines (`n-ruby-8`).

### Named Rules
**The Called-Only Amber Rule.** Amber is spent on one meaning: a chat that is calling for a human. A screen with no call has no amber on it. Warnings, snoozes and statuses use zinc or ruby, never the called tokens.

**The One Green Rule.** Brand green marks the primary action, the Tuntas AI mark and focus. Fills use `n-brand`; text and icons in green use `n-blue-11`. No second accent hue is introduced.

**The Token-Only Rule.** Components use `n-*` utilities or `rgb(var(--token))`, never raw hex, so the `.dark` redefinition reaches them. A color that needs a dark variant gets a token pair in `_next-colors.scss` first.

## Typography

**Display Font:** Geist Mono (with ui-monospace, SFMono-Regular, Menlo, Consolas, monospace), for numbers only
**Body Font:** Geist (with -apple-system, system-ui, Segoe UI, Roboto, Arial, sans-serif)
**Label/Mono Font:** Geist Mono

**Character:** Geist sets every word of UI text, including the former Inter and InterDisplay roles (`font-inter` and `font-interDisplay` map to Geist). Geist Mono is the counter's typeface: it appears where a number is the thing being read. Both are self-hosted variable fonts (`shared/assets/fonts/geist.scss`, SIL OFL 1.1). The overused-font detector exception for both is recorded in `.impeccable/config.json`, justified by the shadcn/ui brand commitment.

### Hierarchy
- **Display** (Geist Mono 600, 1.75rem / 2rem, tabular): the queue number on the call strip's counter display; 1.5rem in the floating strip and below `sm`, 1.25rem in a strip narrower than 26rem.
- **Queue Number** (Geist Mono 500, 1.125rem / 1.5rem, tabular): the left column of each conversation row; 0.875rem in compact rows. Semibold when called.
- **Headline** (Geist 600, 1rem / 1.25rem, -0.01em): the contact name in the conversation header.
- **Title** (Geist 600, 0.875rem / 1.25rem): card headings (the Tuntas AI handoff card), unread row names (read names are 500).
- **Body** (Geist 400, 0.875rem / 1.6): message bubbles and form text.
- **Body Dense** (Geist 500, 0.8125rem / 1.25rem): tab and chip labels, message previews (400), the call strip's name line (600).
- **Label** (Geist 500, 0.75rem / 1rem): badges, channel names, wait times, metadata, counts (400).

### Named Rules
**The Mono-Is-Data Rule.** Geist Mono is for queue numbers, timers and other data a person compares at a glance. It never sets labels, headings or prose.

**The Tabular Numbers Rule.** Every count, wait time and timestamp is `tabular-nums` (globally on `table` and `time`), so numbers do not jitter as they tick.

## Layout

Three-pane operating layout, observed at 1440px: a fixed navigation sidebar on the canvas (about 240px: brand, search with Ctrl K, primary nav, inboxes, the agent's own status at the foot), the conversation list (about 380px: title and filter icons, status tabs, assignee chips, rows), the conversation pane, and an optional contact panel (about 320px) on the right. On phones the list and the conversation are separate screens.

Rows put a fixed queue column first (3.75rem; 3rem compact), then name and wait on one line, a one-line preview, and badges in a wrapping row. Controls sit on a 4px rhythm: gaps of 4, 8 and 12px inside components, 12px list gutters, 16px pane gutters, 12px between stacked cards.

Breakpoints are Tailwind's (`xs` 480, `sm` 640, `md` 768, `lg` 1024, `xl` 1280, `2xl` 1536, `3xl` 1900px), but the pane-level components size to their own width with container queries: the conversation header switches from stacked to a single 64px row at 40rem of its own width; the inline call strip drops the mute label below 34rem and the channel name below 26rem.

**The Container-Not-Window Rule.** Anything that lives inside the conversation pane lays out by the pane's width (`container-type: inline-size`), because opening the contact panel narrows the pane without changing the window.

## Elevation & Depth

Flat tonal layering on zinc, with one hairline shadow. Depth comes from the white ground sitting on the #FAFAFA canvas and from 1px zinc borders; raised controls (solid and outline buttons, inputs, the active tab, inactive chips) and cards (the handoff card, composer) add the shadcn `shadow-sm`. The only larger shadow is `shadow-lg` on the floating call strip, which is the one element that floats over content.

### Shadow Vocabulary
- **Hairline** (`box-shadow: 0 1px 2px 0 rgb(0 0 0 / 0.05)`): raised controls and cards.
- **Float** (`box-shadow: 0 10px 15px -3px rgb(0 0 0 / 0.1), 0 4px 6px -4px rgb(0 0 0 / 0.1)`): the floating call strip only.
- **Focus** (`box-shadow: 0 0 0 3px rgb(14 122 95 / 0.3)`): the focus-visible ring on buttons, chips, links and super admin fields.

### Named Rules
**The One Shadow Rule.** Surfaces use the hairline shadow or none. A heavier shadow means "this floats over the page", which only the floating call strip does.

## Shapes

Gently rounded, standard shadcn geometry. Controls (buttons, inputs, chips, tab tracks, rows, the counter display) are 8px. Badges and the items inside a tab track are 6px, so they nest inside an 8px parent. Cards and bubbles (the handoff card, the floating strip, message bubbles) are 12px. Avatars and the unread count are fully round. Borders are 1px solid zinc; dashes are reserved for two "not yet owned" states: the unassigned badge and the private note.

**The Dashed-Means-Unowned Rule.** A dashed border says "nobody owns this yet" or "the customer cannot see this": the unassigned badge and the private note. It is not used decoratively.

## Components

### Buttons
Standard shadcn buttons, calm and compact.
- **Shape:** gently rounded (8px).
- **Primary:** Counter Green fill, white 14px/500 text, 36px tall with 16px side padding, hairline shadow. Hover and focus-visible drop to 90% green.
- **Outline (slate):** white ground, ink text, 1px zinc outline, hairline shadow; hover fills Zinc Muted. "Selesaikan", "Buka".
- **Ghost (slate):** no fill; hover fills Zinc Muted. Icon buttons and "Matikan bunyi".
- **Brand faded / outline / ghost / link:** green text (`n-blue-11`) on a 10% green fill, a green outline, or nothing.
- **Destructive:** Error Ruby fill, white text.
- **Sizes:** 24, 32, 36 (default), 40px; icon-only buttons are square.
- **Focus / Press:** a 3px focus ring of green at 30%; a 0.98 press scale (0.97 on small sizes); 150ms ease-out transitions; disabled at 50% opacity.

### Chips (assignee filter)
- **Style:** 32px, 8px radius, 13px/500 label with a 12px tabular count in Secondary Text.
- **State:** inactive chips are white with a zinc border and hairline shadow; the pressed chip fills Zinc Muted with no border (`aria-pressed`).

### Tabs (conversation status)
- **Style:** a 36px Zinc Muted track with 3px inset, 8px radius; items are 6px with 13px/500 labels and a tabular count.
- **State:** the active item is a white pill with the hairline shadow and ink text; inactive items are Secondary Text, ink on hover. Arrow keys move between tabs (`role="tablist"`).

### Badges
- **Outline:** white, zinc border, ink 12px/500, 22px tall, 6px radius. Default status badge on rows.
- **Muted:** Zinc Muted fill, no border.
- **Unassigned:** transparent with a dashed zinc border and Secondary Text ("Belum ditugaskan").
- Badge icons are 12px; the Tuntas AI and handoff badges tint their icon green.

### Cards / Containers
- **Corner Style:** 12px.
- **Background:** White Ground on the canvas.
- **Shadow Strategy:** the hairline shadow (see Elevation & Depth).
- **Border:** 1px zinc.
- **Internal Padding:** 12px vertical, 16px horizontal.

### Inputs / Fields
- **Style:** 36px, white ground, 1px zinc outline inset, 8px radius, hairline shadow, 14px ink text, Muted Text placeholders.
- **Focus:** outline turns Counter Green with a 3px green ring.
- **Error / Disabled:** a ruby outline and a ruby message line; disabled at 50% opacity with the weak border.

### Navigation
The left sidebar sits on the canvas: brand switcher at the top, a search field with a Ctrl K hint, primary nav items at 14px with 16px Lucide icons, nested inboxes, and the agent's own avatar and status at the foot. The active item fills Zinc Muted with ink text; hover fills the canvas tone. No colored active indicator.

### Conversation Row (signature)
Queue number first. The 60px column shows the number in Geist Mono (Ink; Muted Text once resolved) over the channel name. Then the contact name (600 when unread) with the wait time or relative time at the right, a one-line preview, and badges. Active rows fill Zinc Muted; selected rows Mint Tint; hover the canvas. When the chat is called, the number sits on a Counter Ink plate in Call Amber, and the time becomes a bell-ring icon plus "Menunggu m:ss" in Call Text.

### Call Strip (signature)
The memorable moment. A 56px band at the top of the conversation pane (or a 22rem card floating bottom-right on pages without a pane): Call Surface tint, a Call Border bottom rule, the counter display (Counter Ink plate, Call Amber number in Display type), who and which channel, the wait and why ("Chat baru" or handed off by Tuntas AI), a "+n more" count, then "Matikan bunyi" (ghost) and "Buka" (outline). It enters with a 200ms ease-out slide of 8px and leaves with a 150ms fade. The plate blinks once per ring (every 5s, `call.mp3`), while the tab title flashes in a background tab. "Matikan bunyi" silences only that call; the per-agent `ui_settings.call_ring_enabled` turns ringing off. Under reduced motion the color stays and the movement stops. It is a live region (`role="status"`).

### Tuntas AI Handoff Card (signature)
A card above the thread: a green sparkles icon, the title "Diserahkan Tuntas AI", "by assistant at time" at the right in Label, and a two-column definition list with the reason. It shows only what the handoff records; no invented summary fields.

### Messages
- **Customer:** `n-slate-4` (Weak Border tone) bubble, ink text.
- **Agent:** Mint Bubble.
- **Tuntas AI:** Mint Tint bubble with a "Sena · Tuntas AI" line led by the green sparkles mark, so AI replies read differently from human ones at a glance.
- **Private note:** the canvas tone with a dashed zinc border and a lock label ("Catatan Pribadi"). Not amber.
- **Error:** ruby surface.

### Identity Source Note
A small Zinc Muted note under the contact name in the contact panel that says where the customer's details came from (prefilled by the website, the pre-chat form, the channel), with a 14px icon.

## Do's and Don'ts

### Do:
- **Do** write every UI string in English (`en.yml` / `en.json`) and Indonesian (`id.yml` / `id.json`); the Indonesian UI must never fall back to English.
- **Do** name the product "Tuntas" and the AI "Tuntas AI" in every visible string, and read the product name from `useBranding`, never hardcoded.
- **Do** show the conversation number as a queue number (`#007`) in Geist Mono wherever a conversation is identified.
- **Do** format dates and times in the interface language through `shared/helpers/timeHelper.js` (Indonesian: "28 Nov 2026, 17.13", 24-hour with a dot).
- **Do** use `n-brand` for green fills and `n-blue-11` for green text and icons.
- **Do** add a light and a dark value in `_next-colors.scss` before using a new color, and check the screen in dark mode.
- **Do** keep controls at 36px with 8px radius, badges and tab items at 6px, cards at 12px.
- **Do** lay out pane-level components with container queries.

### Don't:
- **Don't** use amber, `n-called*` or `n-display` for anything except a chat calling for a human.
- **Don't** set labels, headings or prose in Geist Mono; it is for numbers, timers and data.
- **Don't** write raw hex or rgb values in components; dark mode only works through the tokens.
- **Don't** introduce a second accent hue or color the sidebar's active item.
- **Don't** use shadows heavier than the hairline except on something that floats over the page.
- **Don't** use dashed borders except for unowned (unassigned) and customer-invisible (private note) states.
- **Don't** add choreography to rows and panels; only the call strip moves, and reduced motion stops it.
