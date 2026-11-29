# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Users

- **Primary: in-house customer-service teams** (agents and their supervisors) at Indonesian companies that serve their own customers. One account per company. Their working day happens in the dashboard inbox: reading and answering conversations from every channel, and watching what the Tuntas AI assistant answers on their behalf.
- **End customers** of those companies, who chat through the website widget (and messaging channels) and never see the dashboard.
- **The installation operator** (the company's IT/admin person) who runs the self-hosted instance through the super admin console: accounts, users, platform apps, and instance-wide settings such as Tuntas AI.

## Product Purpose

Tuntas brings every customer conversation (WhatsApp, Instagram, Facebook, TikTok, Telegram, Line, SMS, email and website live chat) into one inbox, with help center, automation, campaigns, CSAT, SLA and performance reports. Tuntas AI answers customers first from the company's FAQs and documents and hands the conversation to a human when it should. Success: no customer waits unnoticed, agents always know who they are talking to, and the AI handles routine questions while staying easy to supervise and take over.

## Positioning

A sovereign, self-hosted customer-experience platform: the company runs it on its own servers, data stays 100% in Indonesia, there is no per-agent limit, and Tuntas AI can run on the company's own OpenAI-compatible LLM gateway (from README.md).

## Operating Context

- Agents work in the dashboard for whole shifts, often with the browser tab in the background while doing other work; an incoming chat must be impossible to miss (the user cites tawk.to's loud incoming-chat alert as the expectation).
- Conversations handled by Tuntas AI sit in the "pending" status; agents monitor them, add private notes, and take over by replying or opening the conversation. Handoffs from the AI must reach a human quickly.
- On the website, the company's own site often already knows the visitor (logged-in customer). It should be able to pass the customer's details to the widget before the chat starts, and the widget can ask for them (pre-chat form), so the agent knows who is chatting (the user cites tawk.to's visitor prefill).
- Dashboard language is Indonesian for the user's account; English is the source language of the code.

## Capabilities and Constraints

- Rails 7 monolith + Vue 3 SPA (Tailwind; newer components in `app/javascript/dashboard/components-next`), widget and help-center portal as separate Vite entries, super admin built on Administrate (ERB). Hard fork of the Chatwoot MIT core.
- Never copy or port upstream `enterprise/` code (proprietary licence); premium features are clean-room rewrites. Keep the MIT `LICENSE` verbatim. Hub telemetry stays opt-in (`ENABLE_HUB_TELEMETRY`).
- Product name "Tuntas"; the AI feature is "Tuntas AI" in every user-visible string, while code identifiers keep upstream names (`Captain::`, `captain_*`).
- i18n: English is the source. UI text added or changed by the redesign is written in English and Indonesian (`en` + `id`); other locales stay a frozen upstream snapshot.
- GitHub CI is manual-only; verification runs locally in the Docker rig.

## Brand Commitments

- Names: Tuntas, Tuntas AI. Logo "Ligatur" (ink wordmark with an amber dot, `docs/logo`) in `public/brand-assets/` (`logo.svg`, `logo_dark.svg`, `logo_thumbnail.svg`); the UI palette follows it (ink, cream, amber); runtime branding comes from InstallationConfig (`INSTALLATION_NAME`, `LOGO`, `LOGO_DARK`, `LOGO_THUMBNAIL`, `BRAND_NAME`).
- The user asked for the current shadcn/ui visual language for the product UI (binding visual constraint).

## Evidence on Hand

- A fictional demo business, "Kopi Senandung (Demo)", with assistant "Sena" on the local instance; it is labelled as fictional and must not be presented as a customer.
- No real customers, testimonials, logos of clients, benchmarks or pricing exist in the repository; none may be invented.

## Product Principles

1. **No chat goes unnoticed.** Incoming chats and AI handoffs reach a human loudly and quickly, even when the tab is in the background.
2. **Know who you are talking to.** Customer identity (prefilled by the website or asked before the chat) is visible to the agent from the first message.
3. **AI first, human always within reach.** What Tuntas AI is doing is visible at a glance, and taking over is one obvious action.
4. **Indonesian-first operations.** Everything an agent or admin reads in their working language is clear, consistent and complete.
5. **Familiar beats clever for daily work.** Agents and admins spend whole shifts here; predictable patterns and fast scanning come before novelty.
