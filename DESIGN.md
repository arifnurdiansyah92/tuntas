---
name: Tuntas
description: Sovereign omnichannel customer-service inbox; a service counter where every waiting chat holds a queue number and a chat that needs a human calls until it is opened.
colors:
  brand-ink: "#0E1412"
  brand-foreground: "#FAF8F4"
  accent-amber: "#E5A019"
  accent-amber-text: "#8A5800"
  accent-amber-tint: "#FCF2DC"
  ai-bubble: "#FBF1DC"
  agent-bubble: "#E9EEEB"
  called-red: "#E2482B"
  called-surface: "#FEF2EE"
  called-border: "#F8CDBF"
  called-text: "#AE3015"
  counter-ink: "#0E1412"
  ink: "#0E1412"
  ground: "#FFFFFF"
  canvas: "#FAF8F4"
  cream: "#F5F1EA"
  stone: "#EFEAE1"
  border: "#E6E0D6"
  border-hover: "#D5CDBF"
  dashed: "#A99F8F"
  muted-text: "#6E675C"
  secondary-text: "#57514A"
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
    backgroundColor: "{colors.brand-ink}"
    textColor: "{colors.brand-foreground}"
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
    backgroundColor: "{colors.cream}"
  input:
    backgroundColor: "{colors.ground}"
    textColor: "{colors.ink}"
    rounded: "{rounded.lg}"
    padding: "8px 12px"
    height: "36px"
  status-tabs-track:
    backgroundColor: "{colors.cream}"
    rounded: "{rounded.lg}"
    padding: "3px"
    height: "36px"
  status-tab-active:
    backgroundColor: "{colors.ground}"
    textColor: "{colors.ink}"
    typography: "{typography.body-dense}"
    rounded: "{rounded.md}"
  status-tab-inactive:
    textColor: "{colors.secondary-text}"
    typography: "{typography.body-dense}"
    rounded: "{rounded.md}"
  assignee-chip:
    backgroundColor: "{colors.ground}"
    textColor: "{colors.secondary-text}"
    typography: "{typography.body-dense}"
    rounded: "{rounded.lg}"
    padding: "0 12px"
    height: "32px"
  assignee-chip-active:
    backgroundColor: "{colors.cream}"
    textColor: "{colors.ink}"
  badge-outline:
    backgroundColor: "{colors.ground}"
    textColor: "{colors.ink}"
    typography: "{typography.label}"
    rounded: "{rounded.md}"
    padding: "0 6px"
    height: "22px"
  badge-muted:
    backgroundColor: "{colors.cream}"
    textColor: "{colors.ink}"
    typography: "{typography.label}"
    rounded: "{rounded.md}"
    padding: "0 6px"
    height: "22px"
  badge-unassigned:
    textColor: "{colors.secondary-text}"
    typography: "{typography.label}"
    rounded: "{rounded.md}"
    padding: "0 6px"
    height: "22px"
  queue-number-called:
    backgroundColor: "{colors.counter-ink}"
    textColor: "{colors.called-red}"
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
    textColor: "{colors.called-red}"
    typography: "{typography.display}"
    rounded: "{rounded.lg}"
    padding: "4px 10px"
  handoff-card:
    backgroundColor: "{colors.ground}"
    textColor: "{colors.ink}"
    rounded: "{rounded.xl}"
    padding: "12px 16px"
  bubble-ai:
    backgroundColor: "{colors.ai-bubble}"
    textColor: "{colors.ink}"
    typography: "{typography.body}"
    rounded: "{rounded.xl}"
  bubble-agent:
    backgroundColor: "{colors.agent-bubble}"
    textColor: "{colors.ink}"
    typography: "{typography.body}"
    rounded: "{rounded.xl}"
  bubble-customer:
    backgroundColor: "{colors.stone}"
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

The inbox is a service counter. Every waiting customer holds a queue number (the conversation number, `#007`), the wait is visible, and a chat that needs a human calls loudly until someone opens it. Everything around that counter is plain shadcn/ui: a white ground, the logo's warm neutrals, ink actions, Geist type, 8px controls, one hairline shadow. The quietness is deliberate; it is what lets the one loud thing, the call, be unmissable for agents who work whole shifts with the tab in the background.

Density is that of an operations tool: 13px scanning text in lists and tabs, 14px reading text in the thread, 36px controls, rows that carry a number, a name, a wait, a one-line preview and a single status badge. Familiar beats clever. Patterns are the standard shadcn set (tabs on a muted track, outline badges, outline and solid buttons); the system's character comes from the queue column, the counter display and the called state, not from ornament.

The same tokens carry four surfaces: the agent dashboard, the settings and Tuntas AI pages, the super admin console (Administrate ERB views restyled with `sa-*` classes, light only) and the customer widget, where each inbox's own `widget_color` themes the header, primary button and customer bubbles. Dark mode works by redefining the same rgb-triplet tokens under `.dark`; components never know which mode they are in.

**Key Characteristics:**
- Queue numbers in Geist Mono as the left column of every conversation row and in the conversation header.
- Red exists only for the called state: tinted strip, ink counter display, red number.
- Ink for primary actions, amber for the brand and Tuntas AI; nothing else is colored.
- Flat warm-neutral surfaces with a single 1px/2px shadow on raised controls and cards.
- Layout that responds to its container's width, not the window's.
- Every string in English and Indonesian; dates and times in the interface language.

## Colors

The palette is the logo's (`docs/logo`, "Ligatur"): ink, cream and an amber dot, applied to the whole product on 2026-11-29 at the user's request. Three voices: ink for "act here", amber for the brand and Tuntas AI, and the queue display's red for "a customer is calling".

All colors are space-separated rgb triplets in `app/javascript/dashboard/assets/scss/_next-colors.scss` (light on `:root`, dark on `.dark`), consumed through Tailwind's `n-*` names in `theme/colors.js`. The hex values above are the light-mode resolution. Every surface (dashboard, auth pages, super admin, widget, portal, CSAT survey) imports the same file. The upstream `--blue-*` / `--iris-*` scales (and `--amber-*`) carry the amber ramp, so legacy `n-blue-*` utilities render amber; `n-slate-*` is the warm neutral ramp with ink at step 12.

### Primary
- **Ink** (brand-ink, `n-brand`): primary button fills ("Ambil alih", "Login", super admin submit), checked checkboxes and switches, unread counts, `accent-color` and `caret-color`. Text and icons on it use **`n-brand-foreground`** (cream-white). In dark mode the pair inverts: cream fill, ink text.
- **Amber** (accent-amber, `n-blue-9`): the logo dot, Tuntas AI marks (sparkles, copilot), text selection (`n-blue-5`), focus and hover hints. Never as a fill under white text. **Amber text** (`n-blue-11`, #8A5800 light / #F0BC57 dark) is the color of links and brand ghost/link buttons; it keeps 4.5:1.
- **Bubbles:** Tuntas AI replies on the amber tint (`n-solid-iris`), agent replies on a cool ink tint (`n-solid-blue`), customers on stone (`n-slate-4`).

### Called
- **Call Red** (called-red, `n-called`): the queue number on the ink counter display, like a red LED at a service counter, and the bell icon of a called row. **Call Surface / Border / Text**: the call strip's tint, rule and "Menunggu … · Chat baru" line. In dark mode the display is raised ink with a ring.

### Neutral
- **Ink** (`n-slate-12`) text; **White Ground** panels and cards; **Canvas** (#FAF8F4, `n-background`) app background and sidebar; **Cream** (#F5F1EA, `n-slate-3`) tab tracks, active rows and chips; **Border** (#E6E0D6, `n-strong`) every 1px line; **Muted** / **Secondary** text in warm grays; **Error Ruby** for destructive actions and invalid fields. Dark mode grounds are ink (#0E1412) with cream text.

### Named Rules
**The Ink Acts Rule.** Solid fills mean "the action": ink in light mode, cream in dark. Text on a fill always uses `n-brand-foreground`, never `text-white`.

**The Amber Accent Rule.** Amber marks the brand and Tuntas AI, links and focus. It is spent in small doses (a dot, an icon, a tint, a line of text), never as a large fill.

**The Called-Only Red Rule.** Call Red, `n-called*` and the counter display mean one thing: a chat calling for a human.

**The Token-Only Rule.** Components use `n-*` utilities or `rgb(var(--token))`, never raw hex, so the `.dark` redefinition reaches them. Exceptions: the logo files and the per-attachment icon tiles.

### Logo
`public/brand-assets/logo.svg` (ink wordmark, amber dot), `logo_dark.svg` (cream wordmark) and `logo_thumbnail.svg` (the "un" ligature mark on an ink tile, 25% radius). Favicons, app icons and the bot avatar (`tuntas_bot.png`) are rendered from the mark; the unread favicon adds a red dot top right. Manifest and theme color: ink.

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

Flat tonal layering on warm neutrals, with one hairline shadow. Depth comes from the white ground sitting on the #FAF8F4 canvas and from 1px #E6E0D6 borders; raised controls (solid and outline buttons, inputs, the active tab, inactive chips) and cards (the handoff card, composer) add the shadcn `shadow-sm`. The only larger shadow is `shadow-lg` on the floating call strip, which is the one element that floats over content.

### Shadow Vocabulary
- **Hairline** (`box-shadow: 0 1px 2px 0 rgb(0 0 0 / 0.05)`): raised controls and cards.
- **Float** (`box-shadow: 0 10px 15px -3px rgb(0 0 0 / 0.1), 0 4px 6px -4px rgb(0 0 0 / 0.1)`): the floating call strip only.
- **Focus** (`box-shadow: 0 0 0 3px rgb(14 122 95 / 0.3)`): the focus-visible ring on buttons, chips, links and super admin fields.

### Named Rules
**The One Shadow Rule.** Surfaces use the hairline shadow or none. A heavier shadow means "this floats over the page", which only the floating call strip does.

## Shapes

Gently rounded, standard shadcn geometry. Controls (buttons, inputs, chips, tab tracks, rows, the counter display) are 8px. Badges and the items inside a tab track are 6px, so they nest inside an 8px parent. Cards and bubbles (the handoff card, the floating strip, message bubbles) are 12px. Avatars and the unread count are fully round. Borders are 1px solid #E6E0D6; dashes are reserved for two "not yet owned" states: the unassigned badge and the private note.

**The Dashed-Means-Unowned Rule.** A dashed border says "nobody owns this yet" or "the customer cannot see this": the unassigned badge and the private note. It is not used decoratively.

## Components

### Buttons
Standard shadcn buttons, calm and compact.
- **Shape:** gently rounded (8px).
- **Primary:** Ink fill, `n-brand-foreground` 14px/500 text (cream fill and ink text in dark mode), 36px tall with 16px side padding, hairline shadow. Hover and focus-visible drop to 90%.
- **Outline (slate):** white ground, ink text, 1px border outline, hairline shadow; hover fills Cream. "Selesaikan", "Buka".
- **Ghost (slate):** no fill; hover fills Cream. Icon buttons and "Matikan bunyi".
- **Brand faded / outline:** ink text on a 10% ink fill, or an ink outline. **Brand ghost / link:** amber text (`n-blue-11`).
- **Amber** (Tuntas AI actions such as copilot submit): amber fill with dark amber text.
- **Destructive:** Error Ruby fill, white text.
- **Sizes:** 24, 32, 36 (default), 40px; icon-only buttons are square.
- **Focus / Press:** a 3px focus ring of the brand at 30%; a 0.98 press scale (0.97 on small sizes); 150ms ease-out transitions; disabled at 50% opacity.

### Chips (assignee filter)
- **Style:** 32px, 8px radius, 13px/500 label with a 12px tabular count in Secondary Text.
- **State:** inactive chips are white with a border and hairline shadow; the pressed chip fills Cream with no border (`aria-pressed`).

### Tabs (conversation status)
- **Style:** a 36px Cream track with 3px inset, 8px radius; items are 6px with 13px/500 labels and a tabular count.
- **State:** the active item is a white pill with the hairline shadow and ink text; inactive items are Secondary Text, ink on hover. Arrow keys move between tabs (`role="tablist"`).

### Badges
- **Outline:** white, border, ink 12px/500, 22px tall, 6px radius. Default status badge on rows.
- **Muted:** Cream fill, no border.
- **Unassigned:** transparent with a dashed border and Secondary Text ("Belum ditugaskan").
- Badge icons are 12px; the Tuntas AI and handoff badges tint their icon amber.

### Cards / Containers
- **Corner Style:** 12px.
- **Background:** White Ground on the canvas.
- **Shadow Strategy:** the hairline shadow (see Elevation & Depth).
- **Border:** 1px #E6E0D6.
- **Internal Padding:** 12px vertical, 16px horizontal.

### Inputs / Fields
- **Style:** 36px, white ground, 1px border outline inset, 8px radius, hairline shadow, 14px ink text, Muted Text placeholders.
- **Focus:** outline turns ink with a 3px ring.
- **Error / Disabled:** a ruby outline and a ruby message line; disabled at 50% opacity with the weak border.

### Navigation
The left sidebar sits on the canvas: brand switcher at the top, a search field with a Ctrl K hint, primary nav items at 14px with 16px Lucide icons, nested inboxes, and the agent's own avatar and status at the foot. The active item fills Cream with ink text; hover fills the canvas tone. No colored active indicator.

### Conversation Row (signature)
Queue number first. The 60px column shows the number in Geist Mono (Ink; Muted Text once resolved) over the channel name. Then the contact name (600 when unread) with the wait time or relative time at the right, a one-line preview, and badges. Active rows fill Cream; selected rows the amber tint; hover the canvas. When the chat is called, the number sits on a Counter Ink plate in Call Red, and the time becomes a bell-ring icon plus "Menunggu m:ss" in Call Text.

### Call Strip (signature)
The memorable moment. A 56px band at the top of the conversation pane (or a 22rem card floating bottom-right on pages without a pane): Call Surface tint, a Call Border bottom rule, the counter display (Counter Ink plate, Call Amber number in Display type), who and which channel, the wait and why ("Chat baru" or handed off by Tuntas AI), a "+n more" count, then "Matikan bunyi" (ghost) and "Buka" (outline). It enters with a 200ms ease-out slide of 8px and leaves with a 150ms fade. The plate blinks once per ring (every 5s, `call.mp3`), while the tab title flashes in a background tab. "Matikan bunyi" silences only that call; the per-agent `ui_settings.call_ring_enabled` turns ringing off. Under reduced motion the color stays and the movement stops. It is a live region (`role="status"`).

### Tuntas AI Handoff Card (signature)
A card above the thread: an amber sparkles icon, the title "Diserahkan Tuntas AI", "by assistant at time" at the right in Label, and a two-column definition list with the reason. It shows only what the handoff records; no invented summary fields.

### Messages
- **Customer:** `n-slate-4` (Weak Border tone) bubble, ink text.
- **Agent:** cool ink tint (`n-solid-blue`).
- **Tuntas AI:** Amber tint bubble with a "Sena · Tuntas AI" line led by the amber sparkles mark, so AI replies read differently from human ones at a glance.
- **Private note:** the canvas tone with a dashed border and a lock label ("Catatan Pribadi"). Not red.
- **Error:** ruby surface.

### Identity Source Note
A small Cream note under the contact name in the contact panel that says where the customer's details came from (prefilled by the website, the pre-chat form, the channel), with a 14px icon.

## Do's and Don'ts

### Do:
- **Do** write every UI string in English (`en.yml` / `en.json`) and Indonesian (`id.yml` / `id.json`); the Indonesian UI must never fall back to English.
- **Do** name the product "Tuntas" and the AI "Tuntas AI" in every visible string, and read the product name from `useBranding`, never hardcoded.
- **Do** show the conversation number as a queue number (`#007`) in Geist Mono wherever a conversation is identified.
- **Do** format dates and times in the interface language through `shared/helpers/timeHelper.js` (Indonesian: "28 Nov 2026, 17.13", 24-hour with a dot).
- **Do** use `n-brand` + `n-brand-foreground` for fills and `n-blue-11` for amber text and icons.
- **Do** add a light and a dark value in `_next-colors.scss` before using a new color, and check the screen in dark mode.
- **Do** keep controls at 36px with 8px radius, badges and tab items at 6px, cards at 12px.
- **Do** lay out pane-level components with container queries.

### Don't:
- **Don't** use `n-called*` red or `n-display` for anything except a chat calling for a human; don't put white text on amber.
- **Don't** set labels, headings or prose in Geist Mono; it is for numbers, timers and data.
- **Don't** write raw hex or rgb values in components; dark mode only works through the tokens.
- **Don't** introduce a second accent hue or color the sidebar's active item.
- **Don't** use shadows heavier than the hairline except on something that floats over the page.
- **Don't** use dashed borders except for unowned (unassigned) and customer-invisible (private note) states.
- **Don't** add choreography to rows and panels; only the call strip moves, and reduced motion stops it.
