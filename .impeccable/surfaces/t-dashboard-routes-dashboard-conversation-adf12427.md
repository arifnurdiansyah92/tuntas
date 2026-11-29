---
version: 1
slug: "t-dashboard-routes-dashboard-conversation-adf12427"
primary_target: "app/javascript/dashboard/routes/dashboard/conversation"
related_targets: ["app/javascript/dashboard","app/javascript/widget","app/views/super_admin"]
---

# Agent inbox and conversation (dashboard) and the shell it sets

Mode: Operate. Visitors: in-house CS agents and supervisors working one shared queue all day, often with the tab in the background.
Job: see who is waiting, take the chat that needs a human, answer with full context, close it.
Content: the Kopi Senandung (Demo) seed (Sena = Tuntas AI, Rina's WhatsApp handoff, chats Tuntas AI is handling, resolved chats).
Constraints: PRODUCT.md (en + id copy, Tuntas AI naming, no enterprise code, components-next + Tailwind tokens, dark mode kept).
Related surfaces that inherit the shell: settings and Tuntas AI pages, super admin (Administrate ERB), the customer widget (pre-chat form, prefill).

Chosen direction: "Antrean Loket", the IMPECCABLE'S PICK card, locked on the decision page on 2026-11-29; code-led build; decision sketch `.impeccable/mocks/decision/model-pick.html`.
Memorable moment: a chat that needs a human calls. Its queue number lights red on an ink counter display and the ring repeats until an agent opens it.
Open: the handoff card shows only what the handoff records (assistant, time, the reason note or category); no invented summary fields.

## Direction contract

THESIS: The inbox is a service counter. Every waiting customer holds a queue number (the conversation number), the wait is visible, and a chat that needs a human calls loudly until someone opens it. Refuses the category default: an avatar list where AI-handled chats hide behind a status filter and a new chat arrives as a 70 ms ding.

OWN-WORLD: Plain shadcn/ui in the palette of the "Ligatur" logo (docs/logo). White ground, warm neutrals (#FAF8F4 canvas, #F5F1EA cream tracks and active rows, #E6E0D6 borders, #6E675C muted text), ink #0E1412 for text and primary fills (cream-white text on them; inverted in dark mode, where grounds are ink), amber #E5A019 for the brand, Tuntas AI marks and selection with #8A5800 amber text for links, the queue display's red #E2482B only for the called state, ruby only for errors. Geist for all UI text; Geist Mono only for queue numbers and wait timers, tabular. Radius 8px on controls, 6px on badges and tab items, 10px on cards; one shadow (0 1px 2px, 5% black). Standard controls: 36px buttons, tabs on a muted track, outline badges, a dashed badge for unassigned.

STORY: The agent sees at a glance how many chats are open, how many Tuntas AI is handling, and which one is calling. They open the calling chat from the strip or the list, read the handoff card and where the customer's details came from, take it over with one button, reply, and resolve. No chat waits unnoticed, even in a background tab.

FIRST VIEWPORT: At 1440: 240px nav (brand, search with Ctrl K, primary nav, inboxes, the agent's own status at the foot); 380px list with the title and filter icon, status tabs (Terbuka n / Ditangani AI n / Selesai), assignee chips (Milik saya / Belum ditugaskan / Semua), and rows with a 60px queue column (20px mono number over the channel name), then name and wait time, a one-line preview and one status badge. The conversation pane carries the 56px call strip (red tint; an ink display with the red number; who, channel and why; Matikan bunyi; Buka) above a 64px header (name, channel, assignee; Selesaikan outline, Ambil alih primary at top right, the primary action). Below: the Tuntas AI handoff card, the thread, and a composer card with a Balas / Catatan pribadi switch. A 300px contact panel shows the identity source note and attributes.

FORM: A service-counter queue (antrean loket) on shadcn/ui; position 1 on my ordered list (the roll assigned #5, Struk Kasir); seed:123a7e43abaf56c8. Signature interaction: the call. A chat that needs a human (new in an inbox without Tuntas AI, or handed off by it) rings a loud two-tone call on a loop, flashes the tab title, and holds the strip and a red row number until this agent opens it. Matikan bunyi silences that call only; a profile switch turns ringing off. Motion grammar: the strip enters once per call (200 ms ease-out slide), the red number blinks once per ring, rows and panels change state without choreography; reduced motion keeps the color, not the movement. Palette re-keyed 2026-11-29, seed: none (pinned): the user chose "Selaraskan UI ke logo: aksi utama tinta #0E1412, nuansa krem hangat, amber jadi aksen merek, dan status panggilan pindah ke warna lain."

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
