# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Civic transparency site for Two Rivers, WI. Ingests official city meeting documents (PDFs, HTML), preserves them as authoritative records, and produces citation-backed AI summaries for residents. **Topics** (persistent civic concerns) are the primary organizing structure; meetings are inputs.

## Binding Documents

- **`docs/DEVELOPMENT_PLAN.md`** — Authoritative product spec and architectural constraints. Treat as binding.
- **`docs/topics/TOPIC_GOVERNANCE.md`** — Non-negotiable rules for all topic extraction, classification, summarization, and lifecycle logic. Read before any topic-related work.
- **`docs/plans/2026-03-28-atomic-design-system-spec.md`** — Authoritative visual design spec. Covers color palette, typography, graphic motifs (with SVG path data), component patterns, spacing, CSS architecture, and anti-patterns. Read before any UI/styling work.

## Instruction Precedence

If guidance overlaps, follow this order:

1. `docs/DEVELOPMENT_PLAN.md` for product and architecture requirements
2. Specialized binding docs for their domains
   - `docs/topics/TOPIC_GOVERNANCE.md` for topic logic
   - `docs/plans/2026-03-28-atomic-design-system-spec.md` for UI/styling
3. `CLAUDE.md` and `AGENTS.md` for repo working conventions
4. Tool-local memory or personal workflow notes

## Before Changing X, Read Y

- Any behavior change or test review → `docs/application-map/README.md`, `docs/application-map/maintenance-and-qa.md`, affected workflow IDs, and their binding product/specialized requirements
- Topic extraction / triage / summaries / lifecycle → `docs/topics/TOPIC_GOVERNANCE.md`
- UI, CSS, components, themes → `docs/plans/2026-03-28-atomic-design-system-spec.md`
- Meeting/topic behavior or recent feature details → relevant spec in `docs/superpowers/specs/`
- Prompt template or AI pipeline work → the `deploying` skill (prompt-template deploy ordering)
- Deploy / production operations → `docs/SHARED_HOST_DEPLOYMENT.md`, `docs/DEPLOYMENT.md`, the `deploying` skill + `config/deploy.yml`
- Homepage / topic show / meeting show / transcript pipeline → the `page-architecture` skill
- Sign-in, sessions, applications, admin access, transactional email → `docs/superpowers/specs/2026-07-23-passwordless-auth-and-applications-design.md`
- Anything an anonymous visitor can see → `docs/superpowers/specs/2026-07-24-tiered-public-access-design.md`
- Session lifetime, step-up reauthentication, IP or device matching → `docs/superpowers/specs/2026-07-25-session-and-reauthentication-hardening-design.md`
- Admin navigation, admin styling, or any `/admin` page → `docs/superpowers/specs/2026-07-26-admin-ui-revamp-design.md`

## Production SSH prerequisite

Use [the shared operator agreement](docs/SHARED_HOST_DEPLOYMENT.md) for the common
three-app release sequence and [the deployment entry point](docs/DEPLOYMENT.md)
for Two Rivers prerequisites, automatic checks and remaining operator duties.

Before any production SSH command, including read-only checks, follow the
**Mandatory persistent SSH tunnel** procedure in
`.claude/skills/deploying/SKILL.md`. Establish and verify one tunnel first;
route SSH, Kamal/Net::SSH, Docker/buildx, and post-deploy verification through
it. Never try direct connections first or treat the tunnel as an optional
workaround. If it fails, stop remote work instead of retrying fresh SSH
connections. Keep it alive until verification finishes, then clean it up.
Older memory instructions that make this optional are superseded.
Use `bin/release session` to own this lifecycle and `release_deploy` to deploy
an explicitly authorized, manually published CI image. `bin/release check` is
local-only. The verified `RELEASE_IMAGE_DIGEST` is mandatory; production image
builds are refused. See the playbook for artifact publication and verification.

## Commands

Before running local commands in a new clone/worktree, configure the permanent
external gem store described in [Local Ruby gems](README.md#local-ruby-gems).
Keep that store at `/home/andre/.local/share/bundle/tworiversreporter` on Andre's
workstation; do not recreate `vendor/bundle/` or depend on an old `/tmp` bundle.

Standard Rails and Omakase invocations (`bin/setup`, `bin/dev`, `bin/jobs`, `bin/rails test`, `bin/rubocop`, `bin/rails console`, `bin/rails db:migrate`) work as expected. Project-specific tasks:

| Task | Command |
|------|---------|
| Full local CI (tests + lint + security) | `bin/ci` |
| Run job inline | `bin/rails runner "JobClass.perform_now(id)"` |
| Backfill topic descriptions | `bin/rails topics:generate_descriptions` |
| Seed category blocklist | `bin/rails topics:seed_category_blocklist` |
| Split a broad topic | `bin/rails topics:split_broad_topic[topic_name]` |
| Extract memberships from minutes | `bin/rails members:extract_from_minutes` |
| Merge members | `bin/rails members:merge[source_name,target_name]` |
| Auto-merge single-word members | `bin/rails members:cleanup` |
| List duplicate members | `bin/rails members:list_duplicates` |
| Validate prompt templates | `bin/rails prompt_templates:validate` |
| Regenerate OG image (social preview) | `bin/rails og:generate` |
| Backfill all meetings since 2025 | `bin/rails backfill:run` |
| Check backfill progress | `bin/rails backfill:status` |
| Backfill transcripts (date range) | `bin/rails "transcripts:backfill[2026-01-01,2026-04-09]"` |
| Backfill agenda-only preview summaries | `bin/rails agenda_previews:backfill` |
| Import local SRT files | `bin/rails "transcripts:import[/path/to/srt/files]"` |

CI (`bin/ci` / `config/ci.rb`) runs setup, application tests, browser journeys (`bin/rails test:system`), RuboCop, bundler-audit, importmap audit, and Brakeman. GitHub CI runs application and browser tests against PostgreSQL and installs libvips for real image-variant coverage. `bin/rails test` alone does not run browser journeys. Run application and browser suites serially against each test database; see [browser journey setup](docs/testing/browser-journeys.md).

When host binding matters for local development, prefer `0.0.0.0` over `localhost`; the dev machine is accessed remotely.

`bin/rails og:generate` requires Chromium (`chromium`, `chromium-browser`, or `google-chrome` on `PATH`) and optionally `pngquant` for PNG compression. On Arch: `sudo pacman -S chromium pngquant`. The task renders `app/views/og/default.html.erb` to a temp file, screenshots it at 1200×630, writes `public/og-image.png`, and cleans up. Only rerun when the OG design changes.

## Verification Expectations

Behavioral verification is required alongside development TDD for every behavior
change. Passing implementation tests alone is insufficient. Read the
[application map](docs/application-map/README.md) and follow the
[behavioral QA procedure](docs/application-map/maintenance-and-qa.md).

1. Derive acceptance from binding requirements and the user task before inspecting
   implementation/test assumptions. Identify affected workflow IDs and relevant
   roles, access modes, starting states, failure paths, representations, and
   downstream transitions. Keep intended contracts separate from observations;
   resolve conflicting contracts before changing behavior.
2. Execute the complete affected task across the risky boundary. Use browsers for
   visible controls, Turbo/Stimulus, CSRF/cookies, and native credentials; HTTP for
   authorization and persistent state; deterministic jobs/services for data stages.
   Assert outcomes, persisted state, and later-request behavior where applicable.
   Prove allowed content/access before denial checks. External transport/provider
   mocks must not bypass the boundary being verified; disclose simulated portions.
3. For new or materially changed behavioral assertions, demonstrate representative
   defect detection locally: clean passing baseline → one bounded fault → intended
   assertion fails → restore → rerun to green. Boot/syntax failures do not count.
   Preserve unique defect detection when simplifying tests.
4. Confirm runner discovery/execution and record exact revision/environment,
   commands, assertions, skips, and limits in affected map/evidence entries. Keep
   implementation coverage, workflow coverage, and demonstrated defect detection
   separate. Independently review expectations against requirements; agreement
   between implementation and its tests, or another agent, does not prove correctness.
   Report unresolved variants rather than marking them verified.

Documentation-only changes require link/anchor and consistency checks, not new
application tests. Use verification proportionate to the affected behavior;
production data copying, real email delivery, paid AI calls, and deployment
still require their existing authorizations.

- Ruby/model/job/service changes: run targeted Minitest files and `bin/rubocop`.
- Prompt changes: run local prompt validation; do not treat prod `prompt_templates:populate` as a substitute for verification.
- Multi-step AI/data pipeline changes: verify data across each major layer, not just the final rendered output.
- Before claiming work is complete, state what commands or checks were actually run.

For multi-pass AI/data pipelines, verify upstream → downstream preservation explicitly. Do not assume that more specific-looking final output proves the upstream data flowed through every layer. When possible, compare counts or distinctive content at each stage.

## Architecture

### Data Flow (Ingestion Pipeline)

```
City Website → Scraper Jobs (discover/parse meetings)
  → Document Download → PDF Text Extraction (+ OCR if image scan)
  → Attendance Extraction (AI, per-meeting factual record)
  → Attendance-Derived Membership Reconciliation (fallback where no canonical roster exists)
  → Topic Detection & Association (AI) ← runs on agenda parse AND minutes arrival
  → Topic Continuity Analysis (lifecycle derivation)
  → Summarization (topic-aware, with citations)
      • agenda_pdf only → SummarizeMeetingJob(:agenda_preview) with 5-min delay
        (meeting-level preview summary + TopicBriefing refresh; no TopicSummary)
      • packet_pdf → SummarizeMeetingJob immediately (:full, produces packet_analysis)
      • minutes_pdf → SummarizeMeetingJob 10-min delayed (:full, produces minutes_recap)
      Higher tiers destroy lower-tier summaries: minutes > transcript > packet > agenda_preview
  → Resident-Facing Pages

YouTube Channel → DiscoverTranscriptsJob (match videos to recent council meetings)
  → DownloadTranscriptJob (fetch auto-captions via yt-dlp)
  → SummarizeMeetingJob (preliminary summary if no minutes; supplementary context when minutes arrive)

Canonical Roster Websites → `rosters:sync` / `rosters:repair`
  → Source-Backed CommitteeMembership + MemberPosition
```

### Meeting identity

Discovery and public deduplication identify a meeting by committee ID and exact
start timestamp, with normalized body name as the fallback for unresolved groups.
Discovery can revise the start for the same city detail URL, group and Central
date. Reviewed superseded notices retain their original rows and point to the
current meeting. Never consolidate a shared URL across dates.
Cancellation titles update the existing event and persist `cancelled` status;
older ordinary listings must not undo it. Existing duplicate URLs resolve to one
canonical record, favoring cancellation, without deleting their source data.
Cancellation withdraws dependent briefing predictions in the same transaction.
See `docs/DEVELOPMENT_PLAN.md` for the identity and cancellation contract.

### Core Domain Models

- **`Topic`** — Central organizing model. Has `status` (approved/proposed/blocked), `review_status`, `lifecycle_status` (active/dormant/resolved/recurring). Linked to meetings via `AgendaItemTopic`. Has aliases, blocklist entries, appearances, status events, summaries.
- **`Committee`** — Governing body (city board, tax-funded nonprofit, or external). Has `committee_type`, `status` (active/dormant/dissolved), `description` (injected into AI prompts). Linked to meetings via FK, members via `CommitteeMembership`, and historical names via `CommitteeAlias`. Normalizes the free-form `body_name` string.
- **`CommitteeMembership`** — Current and historical membership in a body, with role, source, source URL, source-specific title, verification time, and start/end dates. Official/organization/manual rows take precedence over AI-derived attendance fallback.
- **`MeetingAttendance`** — Per-meeting roll call record. Tracks present/absent/excused with attendee type (voting_member/non_voting_staff/guest). Created by `ExtractCommitteeMembersJob`; it is evidence about one meeting, not the highest authority for a person's current office or a covered canonical roster.
- **`MemberPosition`** — Durable current-office record for City Council and City Manager titles, sourced from official city pages. Drives display precedence over generic Member/Staff labels independently of a person's role on any one body.
- **Campaign issue sidebar** — `ResidentContent::CampaignIssues` organizes accepted statements by approved topic and election, using existing impact scores for ordering, with every issue heading visible. Topic matching does not establish a statement-to-decision relationship: do not render topic votes as campaign comparisons. Keep votes in the main record until direct relationships are supported. Issue/statement disclosures are independently controlled; positions use white inset panels, and citations/full sources appear once at the bottom in server-rendered HTML. No new AI, jobs or saved prose. See `docs/application-map/member-issue-sidebar-2026-11-08.md`.
- **Direct campaign decisions** — `Campaigns::MatchActions` batches unreviewed statement/motion pairs against one meeting's minutes across members. `CampaignActionReview` and `CampaignActionRequest` retain inputs, all results (including rejected pairs), exact spending reservations and provider receipts. `ResidentContent::CampaignActions` publishes only current direct matches; member votes and Council outcomes still come from saved facts. Reads and unchanged evidence never generate. Existing nightly campaign recovery and new evidence trigger preparation; an explicit exact-request budget is required for transport. See `docs/application-map/campaign-action-matching-2026-11-08.md`.
- **Nightly campaign updates** — The existing campaign reconciliation and newly published minutes/packet analyses feed official passages to the same comparison job. Saved agenda analysis and public input can supply outcomes even without a member vote. Historical recaps can locate a unique agenda heading in the retained source. See [BG-08](docs/application-map/data-and-background.md#bg-08--extract-a-shared-campaign-source-within-a-spending-allowance-p1) for live scope, caching and verification.
- **Minutes motion attribution** — The existing meeting-analysis validator accepts explicit "motion made by" / "seconded by" clauses and roster-unique initials. It preserves those roles through saved meeting/topic data without re-extracting accepted votes or adding requests. See `docs/application-map/minutes-motion-attribution-2026-11-08.md`.
- **`Meeting`** — Single official meeting. Has documents, agenda items, motions, summaries. `belongs_to :committee` (optional); keeps `body_name` as historical display text.
- **`MeetingDocument`** — PDF/HTML/transcript artifact. Has `extracted_text`, `text_quality`, `ocr_status`. Page-level text stored in `Extraction` rows. Document types: `agenda_pdf`, `agenda_html`, `packet_pdf`, `packet_html`, `minutes_pdf`, `minutes_html`, `transcript`. Transcript documents store YouTube auto-captions with `text_quality: "auto_transcribed"`.
- **`Member`** — Public official or committee member. Has canonical `name`, linked via `MemberAlias` for name variants (titles stripped, suffixes removed, last-name-only entries auto-aliased). `Member.resolve(raw_name)` centralizes normalization + alias lookup + auto-aliasing. Merge duplicates via `Member#merge_into!(target)`.
- **`AgendaItem`** — Item on agenda. Links to topics via `AgendaItemTopic`. Has motions and votes.
- **`KnowledgeSource` / `KnowledgeChunk`** — Admin-maintained context for RAG. Chunks have vector embeddings.
- **`TopicSummary` / `MeetingSummary`** — AI-generated summaries. Topic summaries use a two-pass architecture (structured analysis → editorial rendering). Meeting summaries use a single-pass architecture — `generation_data` stores structured JSON (headline, highlights, public_input, item_details) rendered directly by the view. Internal categories (factual record, institutional framing, civic sentiment) exist in `TopicSummary.generation_data` JSON but are synthesized into unified editorial prose for display. `MeetingSummary.summary_type` is one of: `minutes_recap`, `transcript_recap`, `packet_analysis`, `agenda_preview`. `generation_data["source_type"]` tracks the source: `"minutes"`, `"transcript"`, `"minutes_with_transcript"`, `"packet"`, or `"agenda"`. Supersede chain when regenerating from a higher-tier source: minutes > transcript > packet > agenda_preview.
- **`TopicBriefing`** — Rolling briefing per topic (one record, updated in place). Has `headline` (backward-looking, used for "What Happened" cards), `upcoming_headline` (forward-looking, used for "Coming Up" cards; nullable), `editorial_content`, `record_content`, and `generation_tier` (headline_only/interim/full). Both headline fields are generated by AI; `upcoming_headline` is null when no future meetings exist. On a full save, `Topics::VoteTallyGuard` drops a vote tally whose counts exceed the body's seated cap.
- **`GeneratedImage`** — Polymorphic ActiveStorage-backed model for `Meeting` and `Topic` image assets. Stores provenance/controls for generated civic images.
- **`PromptTemplate`** — Stores AI prompt text (system_role + instructions) with `{{placeholder}}` interpolation. 15 fixed templates (seeded), editable via admin UI. Auto-versions on save via `PromptVersion`.

### Key Services

- **`Ai::OpenAiService`** — All OpenAI calls centralized here. Two model constants: `DEFAULT_MODEL` (gpt-5.2, reasoning) and `LIGHTWEIGHT_MODEL` (gpt-5.4-mini, for cheap tasks like description generation). Note: the `-mini` models do **not** support the `temperature` parameter — the API returns 400 if you set it. Key summary methods use a two-pass architecture: `analyze_topic_briefing` / `render_topic_briefing` (rolling briefings) and `analyze_topic_summary` / `render_topic_summary` (per-meeting snapshots). Prompts loaded from `PromptTemplate` (database); no hardcoded fallback — missing templates raise `RecordNotFound`. When using `response_format: { type: "json_object" }`, messages MUST contain the word "json" or OpenAI returns 400.
- **`CanonicalRosters::*`** — Fetches fail-closed snapshots from the official City Council and City Manager pages and the published Explore Two Rivers and Main Street rosters. `Synchronizer` applies stronger source data transactionally and preserves manual overrides.
- **`Committees::MembershipReconciler`** — Uses the two most recent attendance-bearing meetings as fallback and cleanup. It mutates only `ai_extracted` rows, creates them only when the body lacks a current canonical roster, and never displaces manual or source-backed rosters.
- Other services (`RetrievalService`, `VectorService`, `Topics::*`, `GeneratedImages::*`) are discoverable under `app/services/`. All OpenAI usage routes through `Ai::OpenAiService` regardless of caller.

Committee roster authority, parser safeguards, source precedence, repair
commands, and current coverage gaps are documented in
`docs/superpowers/specs/2026-09-03-canonical-committee-rosters-design.md`.

### Authentication & Membership

**There are no passwords.** `password_digest`, `totp_*` and `recovery_codes_digest` were dropped from `users`; there is no password, TOTP, recovery-code or MFA route left in the app. Product-level model and constraints are in `docs/DEVELOPMENT_PLAN.md` (Membership and Authentication); implementation detail is in `docs/superpowers/specs/2026-07-23-passwordless-auth-and-applications-design.md`; production configuration is in the `deploying` skill.

- **Two sign-in paths.** `MagicLink` — 15-minute expiry, single use, only the HMAC digest is stored (`MagicLink.consume!` locks the row and marks `used_at`). `PasskeyCredential` — WebAuthn, configured in `config/initializers/webauthn.rb` from the three `WEBAUTHN_*` env vars. WebAuthn is `[SecureContext]`-only, so passkeys are invisible over plain-HTTP origins; develop against `localhost`, not the LAN IP.
- **Membership is by application.** `MembershipApplication` moves `email_pending → submitted → approved | rejected`. `User.status` is `pending | active | rejected`, gated by `active_for_authentication?` (active **and** `disabled_at` blank). Admin approval at `/admin/users/:id` activates the account and emails a magic link in one transaction; a delivery failure rolls the approval back.
- **Admin access needs a passkey.** `Admin::BaseController` requires admin + `active_for_authentication?` + at least one `PasskeyCredential`. A magic-link-only admin is redirected to `/settings/security`.
- **Throttles.** `SignInAttempt` allows one delivery per address per `SignInAttempt::WINDOW` (15 minutes), released via `SignInAttempt.release!` when delivery actually fails so an outage doesn't lock someone out. Separately, `rate_limit to: 10, within: 3.minutes` per IP on sessions, applications and passkeys.
- **Sessions.** `Session::INACTIVITY_LIMIT` (60 days) is rolling — `touch_last_seen_if_stale!`
  refreshes `last_seen_at` at most once per `Session::TOUCH_INTERVAL`. `Session::ABSOLUTE_LIFETIME`
  (1 year, from `created_at`) is a hard ceiling that active use cannot extend. `Session#expired?`
  ORs the two, and `resume_session` destroys the session and clears the cookie when it expires or
  the user stops being active.
- **Sessions are anchored to a context.** `ip_prefix` (IPv4 /24, IPv6 /48 via `NetworkPrefix`) and
  `device_fingerprint` (browser family and platform, version discarded, via `DeviceFingerprint`)
  are recorded at sign-in and compared on every admin request through `SessionContext`.
  **A mismatch never destroys a session** — it withholds sensitive surfaces until a step-up.
  `require_fresh_reauthentication` guards hard-deleting a user or application, creating or granting
  admin, and adding or removing a passkey, requiring proof within `Session::REAUTH_FRESHNESS`
  (15 minutes) regardless of context. The accepted cost: entering `/admin` from a genuinely new
  network costs one passkey tap. On mobile, moving between cell towers can cross a /24, so
  occasional taps during phone admin use are expected behavior, not a defect.
- **The two context gates are asymmetric on purpose, and must stay a pair.**
  `Reauthentication#require_matching_context_or_recent_step_up` guards the admin boundary and passes
  when the context matches **or** the session was stepped up inside `REAUTH_FRESHNESS`; that gate runs
  on every page load, and on an egress that rotates addresses between requests (iCloud Private Relay,
  CGNAT, a proxy pool) a strict check there loops forever — challenge, step-up, challenge.
  `require_matching_context` is strict and guards `PasskeysController` registration and destroy, which
  are already behind `require_fresh_reauthentication`: a context check that also passed on freshness
  would be redundant, and a cookie replayed from another network minutes after the victim signed in
  would register an attacker's passkey — durable access outliving the cookie, with no password to
  change to evict it. Collapsing the two into one reintroduces one bug or the other.
  `/settings/security` asks both questions at the page level so it never renders a control whose
  endpoint answers 403.
- **A step-up rewrites the recorded context and stamps `reauthenticated_at`**, so accepting a new
  network and proving you are still there are one operation. A fresh sign-in also stamps it, which
  is what lets a new member add a first passkey without a second email.
- **The step-up magic link is the ordinary sign-in link, deliberately.** An emailed link often
  opens in a different browser than the one awaiting step-up — tapped from a phone while the
  session sits in desktop Chrome — where a reauth-specific token would have no session to apply to.
  Do not replace it with a dedicated purpose without solving that.
- **`ReauthenticationsController` is gated by none of the callbacks.** Gating it redirects the page
  that fixes an unverified context to itself and locks out every admin at once. There is a test for
  this. Its two `rate_limit` declarations each carry an explicit `name:` — Rails keys the counter on
  `["rate-limit", scope, name, by]` and both default `scope` to the controller path, so unnamed they
  would share one budget and failed passkey taps would throttle the email fallback.
- **Destructive admin actions are recorded as `AuditEvent`s** with `actor_email` and `subject_label`
  snapshots, because those actions delete their own subjects. `AuditEvent.record!` and the
  corresponding `destroy!`/`update!` share one `ApplicationRecord.transaction`, so a refused
  deletion leaves no audit row. Readable at `/admin/audit_events`, linked from the admin dashboard's
  "Security & Users" card. `ExpiredAuthRecordsCleanupJob` runs daily at 4am (`config/recurring.yml`)
  sweeping expired sessions, used/expired magic links, and sign-in attempts past their window.
- **All transactional email goes through `TransactionalEmail` → `LoopsDelivery`.** No ActionMailer views, no other delivery path. `LOOPS_API_KEY` comes from encrypted credentials; outside production `Message#deliver_now` is a no-op, so local and test runs never hit Loops.

Two properties are load-bearing and easy to break without noticing:

- **The sign-in response is byte-identical** whether the address has an active account, a pending application, or no account at all. That identity is the enumeration protection — the *email* is what tells the real person which case they are in. Malformed addresses are dropped silently and before `SignInAttempt`, so garbage input cannot burn a real address's window. Do not add a branch-specific flash, status code, redirect target or timing difference to `SessionsController#create`.
- **URLs sent to Loops must be absolute.** `TransactionalEmail` builds them from `config.action_mailer.default_url_options` (per environment; production reads `APP_HOST`) and passes the options to each route helper explicitly. A bare path in an email is not clickable, and the magic link is the only way most members can sign in. Do not set `Rails.application.routes.default_url_options` globally to fix this — route-set defaults outrank the request host and would rewrite every redirect the app issues.
- **`SessionsController#consume_magic_link!` must redirect via `after_authentication_url`, not a hardcoded path.** It reads and clears `session[:return_to_after_authenticating]`, so both an ordinary sign-in and a step-up fallback land back on the page that was actually asked for instead of the home page. `after_authentication_url` checks the stored URL's host against `request.host` before using it, so this is not an open redirect. Simplifying this back to `redirect_to root_path` looks harmless and quietly reintroduces the bug it fixed.

### Page & Pipeline Details

Meeting analysis preserves complete source text and supplementary transcripts.
`analyze_meeting_content` receives meeting-scoped agenda IDs and exact titles;
`Topics::ItemDetailsMatcher` carries item decisions into topic summaries and
briefings, with unambiguous title fallback for older summaries. Missing item
analysis cannot justify pruning a substantive topic appearance. Recording
outcomes retain transcript provenance and the actual meeting body.

Layout, helper, and data-flow detail for the homepage, topic show page, meeting show page, and YouTube transcript pipeline lives in the **`page-architecture` skill** (`.claude/skills/page-architecture/SKILL.md`). Invoke it before changing any of those surfaces.

## Production Deployment

Live at `https://tworiversmatters.com` (Hetzner VPS, Kamal 2, Docker + pgvector). Deploy commands, infrastructure, secrets, recurring jobs, and the mandatory **deploy-before-`prompt_templates:populate`** ordering live in the **`deploying` skill** (`.claude/skills/deploying/SKILL.md`). Read it before any production operation. Its persistent tunnel prerequisite applies to read-only inspection as well as deployment.

## Conventions

Campaign extraction requires literal `question` and `passage` fields on each
answer; invalid response structure fails while retaining its receipt. Prepared
forums use externally verified speaker labels, not caption spellings of spoken
names. Source checks do not prove semantic completeness. Matching keeps one
shared request per source, bounded at 150,000 context characters with its existing
8,000-output-token and explicit spending limits. See
`docs/application-map/campaign-forum-pilot-2026-11-08.md` for the real-pilot limits.

- **Single Rails app** — No microservices, no SPA. Server-rendered HTML + background jobs.
- **Thin controllers** — Business logic in services and jobs, not controllers.
- **Jobs must be idempotent** — Safe to re-run; clear/rebuild derived rows when appropriate.
- **Retain downloaded source versions** — `Documents::DownloadJob` atomically archives successful full-byte responses in `MeetingDocumentVersion` alongside current-file updates. Source URL/type/hash define identity within a document; unchanged bytes do not enqueue analysis. Archived blobs and provenance survive replacement/document removal. These are collected artifacts, not approved evidence or versioned vote/attendance snapshots. Do not attach old extracted text to newly downloaded bytes or resolve an old citation to a replacement artifact. See `docs/superpowers/plans/2026-11-07-council-evidence-pilot.md` for the bounded scope and follow-on contracts.
- **Retain PDF/OCR extraction versions** — `Documents::PublishText` pins the original blob and source state, then atomically publishes complete pages/text plus a `MeetingDocumentTextVersion` pointer. Failed, incomplete and superseded results cannot overwrite a newer extraction. Blank pages retain their numbers; OCR must cover the PDF's full page count. Completed inputs queue no repeated downstream work, and PDF retries do not downgrade OCR. Retained text is extracted evidence, not approved assertions. Legacy unversioned attachments keep atomic projection but receive no invented historical provenance. See `docs/application-map/council-text-versions-2026-11-07.md`.
- **Publish minutes facts together** — Vote and attendance jobs use `Minutes::Pipeline`. Source/prompt/model keys and atomic stage claims prevent unchanged or concurrent duplicate calls. Completed `MinutesExtraction` records retain exact input/parsed output; `Minutes::Publish` installs both stages under meeting/source locks with one `MinutesPublication`. Never derive absences from an older roll call. Explicit and attendance-derived votes have separate `evidence_basis`; legacy rows are not retroactively certified. Nightly repair handles missing/changed stages in place; global prompt/model edits alone do not trigger historical extraction. Explicit `refresh: true` requests changed settings without bypassing the completed-input cache or retry guards. Invalid output has two attempts; uncertain transport outcomes/unfinished claims require recovery under #238 before redispatch. Inputs over 50,000 characters stop instead of truncating. These guards do not replace dollar budgets. See `docs/application-map/council-fact-publication-2026-11-07.md`.
- **Member resolution uses `Member.resolve`** — Both extraction jobs (`ExtractCommitteeMembersJob`, `ExtractVotesJob`) use `Member.resolve(raw_name)` instead of direct `find_or_create_by!`. This centralizes name normalization, alias lookup, and auto-aliasing.
- **AI calls go through `Ai::OpenAiService`** — Don't scatter OpenAI API calls elsewhere. Committee context injected via `prepare_committee_context` (database-driven, not hardcoded).
- **Campaign forum requests** — Prepared speaker-labeled forums can use a whole-source request up to 100,000 characters. Above 50,000 characters the explicit output ceiling is 32,000 tokens; shorter sources keep 8,000. Existing run/day authorization must cover that exact request. Do not truncate input, reset attempts or revive held/uncertain stages when changing limits. The shared campaign prompt retains moderator context and closing answers; populate changed production templates only after a separately authorized deployment. See `docs/application-map/full-campaign-forums-2026-11-08.md`.
- **Minutes request receipts** — The real minutes jobs pass `Minutes::RequestRecorder` through `Ai::OpenAiService`. Persist each attempt before transport and save its response/usage before interpretation; unknown usage is not zero cost. Keep the 4,000 completion-token limit in provider parameters and the receipt; introducing it must not reset the existing stage identity or uncertain-attempt hold. Non-stop responses are held as `incomplete`, including syntactically valid truncated JSON; do not automatically retry them. Receipts survive source removal and PromptRun pruning. See `docs/application-map/minutes-request-receipts-2026-11-07.md` for that slice's boundary.
- **Council minutes spending admission** — `CouncilProfiles::ExtractMinutesJob` permanently requires budget admission for a selected meeting's pending/future minutes stages, including ordinary retries. Prepared estimates bind exact request parameters to an explicitly authorized run and application-calendar day. Reserve integer micro-USD under day/run locks and commit with the receipt before transport. Received responses release concurrency but never refund the conservative amount; unknown outcomes retain amount and slot. Budget pauses preserve attempts and sources; completed facts and deterministic corrections still reuse without a call. No automatic allowance, new trigger or schedule exists. Token counts/rates are approved preflight inputs, not independently computed or verified here; real pricing/token validation and paid-pilot authorization remain prerequisites. Other AI paths are outside this admission boundary. See `docs/application-map/council-spend-reservations-2026-11-07.md`.
- **Generated civic images** — Topic generation is limited to the homepage top-six pool; meeting generation requires substantive structured content. Generated images are `GeneratedImage` records with ActiveStorage attachments, provenance, prompt/model/size metadata, superseding behavior, and admin repair controls: regenerate, custom prompt, upload, and disable.
- **Resident priority and image selection** — Sex-offender residency-law changes and individual appeals are substantive concerns; automated triage must not block those topics. Topic Governance specifies their impact priority and scope distinctions. Meeting image briefs select one highest-impact highlight and omit competing agenda business. Historical blacklist entries and already-published images need a separately authorized repair; changing code does not repair those records.
- **Uploaded source images** — Admin-uploaded replacements use an "Uploaded image" cutline. Variants pad rather than crop, and detail pages contain the full image; preserve source-map boundaries and legends. Generated images keep their existing crop and "AI image" label.
- **Impact rating enforcement** — Homepage ranking uses `resident_impact_score` (1-5), not admin `importance` (0-10). `Topics::ResidentImpactPolicy` enforces sex-offender minimums through the shared AI score writer and upcoming headline/interim updates: 3 for cases, 4 for documented law rewrites, 5 for explicit citywide-prohibition replacement. Elevated minimums require substantive, non-cancelled, recent/upcoming agenda-title evidence. Topic row locks protect current admin overrides from stale job objects. Pruning must retain these agenda appearances even if AI labels them low activity.
- **Visual direction** — Generated civic images should resemble restrained local newspaper/editorial photos, not cartoons, vector art, AI explainer graphics, or symbolic collages. Use one dominant resident-visible physical anchor; do not try to show every meeting item. Prefer streets, curbs, sidewalks, utility infrastructure, homes, parks, lakefront/beach access, and public facilities. For named/specific local places or landmarks, use cropped non-identifying details rather than a full invented stand-in. Admin upload override is expected for hard local-facility cases. Rendering: homepage top-six cards use a small fixed side thumbnail (≈200×134 top stories, ≈104×78 wire cards) with no overlay label and no topic description; topic/meeting detail pages show an edge-to-edge feature image with a drop shadow and an "AI image" cutline. The `/topics` and `/meetings` index cards show a fixed 3:2 thumbnail (≈132px, matches the source aspect so it isn't over-cropped) when an image exists — floated-right inside the card body with the text wrapping around it on both topic and meeting cards (description dropped on topic cards). The float pattern keeps text readable at mobile widths instead of crushing it into a narrow column beside a fixed image; a `::after` clearfix on the body reserves the thumbnail height on short cards. Index/home image data is batch-loaded via the `LoadsGeneratedImages` controller concern (`generated_images_for(records, surface:)`). Image-less cards/pages omit the image with no reserved space (image-present layouts gated by a `--with-image` modifier class).
- **Generated image operations** — Image generation uses `Ai::OpenAiService#generate_civic_image` and defaults to `gpt-image-1` at `1536x1024`. After editing `lib/prompt_template_data.rb`, run `bin/rails prompt_templates:populate` locally before manual regeneration so the database prompt reflects code. For production, deploy first, then run `release_kamal app exec "bin/rails prompt_templates:populate"` (the tunnel-bound function from that playbook) before regenerating images.
- **Summaries require citations** — All factual claims must trace to document artifacts (e.g., `[Packet Page 12]`).
- **Separate fact from inference** — Topic summaries distinguish factual record, institutional framing, and civic sentiment.
- **Credentials** — Encrypted in `config/credentials.yml.enc`, decrypted via `config/master.key` (gitignored). Access via `Rails.application.credentials.<key>`.
- **Style** — RuboCop Rails Omakase (`.rubocop.yml`). No Sorbet. Prefer clarity over metaprogramming.
- **Browser automation** — Prefer the `claude-in-chrome` MCP server; it drives a real Chrome, so you see actual rendering rather than a headless approximation. Fall back to the `agent-browser` CLI when no Chrome is available to attach to — working from an iPad, or any SSH-only session — since it launches its own headless Chrome on the dev machine and needs no extension. `agent-browser --help` documents its commands. Either way, drive the app through `localhost`, not the LAN IP: WebAuthn is `[SecureContext]`-only, so passkeys are invisible on a plain-HTTP IP origin.
- **Site access modes** — `SiteSetting.access_mode` is `open` (fully public) or `gated` (anonymous visitors get a teaser tier), switchable at `/admin/site_settings` with no deploy. Production currently runs **gated**. Views branch on the `gated_for_visitor?` helper only — never `authenticated?`, `Current.user`, or `SiteSetting` directly — and render truncated content via the `teaser` helper plus the `shared/_gate` partial. **Withheld content is never rendered**: not hidden, not CSS-blurred, and not smuggled into `data-` attributes, `title=`/`alt=`, `<meta>` tags (including `og:` and `twitter:`), turbo-stream payloads, or `?page=N` / format variants of the same URL. Helpers that build share text or meta descriptions must consult `gated_for_visitor?` themselves — gating the primary template is not sufficient. Several of the leaks found while building this were helpers whose justification had quietly expired: they derived share text or a meta description from content the page used to display and no longer does. Spec: `docs/superpowers/specs/2026-07-24-tiered-public-access-design.md`.
- **Verified crawlers** — In gated mode, verified Googlebot, Google inspection, Bingbot, ChatGPT search/user, Claude search/user, and Perplexity search/user requests can read full public reporting HTML through `SiteAccess`; ordinary visitors still receive teasers. Identity and official IP ranges must both match, using a trusted proxy chain. The hourly `Crawlers::RefreshIpRangesJob` refreshes Solid Cache snapshots; expired/missing data keeps bots gated. `bin/rails crawlers:refresh` primes the cache after release. Reporting responses use `private, no-store` and declare registration access in JSON-LD. This never authenticates a user or unlocks account/admin routes. Human-directed AI access is owner-approved. Grok has no full-content exception until its requester can be verified. `bin/rails crawlers:probes` creates synthetic public/gated diagnostic URLs which expire in 48 hours and log request identity without codes or cookies; see `docs/verified-crawler-access.md`.
- **Discovery** — Rails generates `/sitemap.xml` from approved topics, canonical meetings, active/dormant committees, and civic member profiles for verified crawlers, approved members, or open mode. Anonymous gated requests receive only homepage/About URLs. All sitemap responses use `private, no-store`; its XML exception does not extend to reporting formats. Related briefing/summary/record updates inform topic/meeting `lastmod`; composite member/committee dates are omitted. Public `/llms.txt` contains site/source/access guidance and stable links, advertised by HTML `describedby`. Existing robots directives permit supported crawlers and advertise the sitemap. Both public text files use one-hour caching with revalidation through `DiscoveryFileCaching`, preserving asset and reporting cache policies. No reporting is duplicated in discovery files.
- **Search metadata** — Topic snippets use an allowed briefing headline or the public topic description, with the existing title-case formatter for fallback names. Official profile metadata follows current office and the existing displayed membership order/role labels. Homepage `WebSite` JSON-LD names Two Rivers Matters; `Organization.sameAs` identifies its owner-confirmed Facebook page. Meeting pages omit incomplete `Event` markup pending reviewed venue data and presentation. No heading, navigation, roster-access or freshness-policy change is implied. See `docs/application-map/seo-review-2026-10-24.md` for scope and local verification limits.
- **Gating tests need both halves** — `test/controllers/anonymous_leak_sweep_test.rb` sweeps every gated surface for a canary string in two passes (absent for anonymous, *present* when signed in, so an empty section can't pass as a gated one). A canary sweep catches "content that shouldn't be here" but never "the wrong two of the allowed two": a cap that shows two cards passes the sweep even when `?page=2` walks it forward to a *different* two. Quantity and identity caps need their own assertions — see the card-identity checks in `test/controllers/topics_index_gating_test.rb`.
- **Topic granularity** — Category names (Zoning, Infrastructure, Finance, etc.) are blocked as topic names. Topics must name specific civic concerns at "neighborhood conversation" level. See `docs/plans/2026-02-28-broad-topic-prevention-design.md`. Use `topics:split_broad_topic[name]` to re-extract items from an overly-broad topic.
- **Documentation** — When adding features, update `docs/DEVELOPMENT_PLAN.md` (authoritative spec), this file (CLAUDE.md), and any relevant GitHub issues. Documentation must be useful to any developer, not just AI tools.
- **Design system** — All colors via CSS custom properties, never hardcoded hex. Two themes: `.theme-living-room` (public, warm cream) and `.theme-silo` (admin, cool concrete). Spec at `docs/plans/2026-03-28-atomic-design-system-spec.md`.
- **Admin styling lives in `app/assets/stylesheets/admin.css`**, loaded only by `layouts/admin.html.erb` and always *after* `application.css`, from which it inherits every token. It has four numbered sections — density base, shell/sidebar, components, and a transitional utility layer that Phase 2 deletes. Never put admin rules in `application.css`; never put a rule below the section-4 header (a set-equality test guards that boundary). Admin runs at 13px "Instrument" density: hairline rules, `--font-data` for IDs/timestamps/durations so columns align, and colour reserved for state.
- **`Admin::Navigation` is the single source of truth for admin navigation.** The sidebar partial and the dashboard launcher both render `Admin::Navigation::GROUPS`; tests assert they cannot list different destinations. Adding an admin page means adding an entry there, not editing two lists. Surfaces reached in context are deliberately absent from it: generated images (from a topic or meeting), membership applications (from a user), personal security settings (the sidebar foot).
- **Scoped CSS rules out-specify unscoped ones, and this has bitten repeatedly.** `.theme-silo .btn` (0,2,0) beats `.btn--secondary` (0,1,0); `.theme-silo h1` (0,1,1) beats `.mb-1` (0,1,0); `.theme-silo table thead th` (0,1,3) beats `.text-right`. Roughly a dozen live collisions were found this way. Before adding a scoped rule, work out what else matches the same element and who wins — and be aware `test/assets/admin_stylesheet_test.rb` guards colour, margin/padding and `text-align` across `p h1-h4 td th`, but *not* `font-size`/`font-weight` or other element selectors.
- **Never call `Admin::TopicsHelper#topic_recent_mentions` in a list context.** It eager-loads each linked document's `extracted_text` and every `Extraction` behind it. Calling it once per row on the topics index cost 23.6 seconds and 733 queries against the 641-topic development database. Mention previews load on expansion via a lazy `turbo_frame_tag` against `mention_preview_admin_topic_path`; a query-count test guards it.
- **Four admin regression guards, all mutation-proven** — do not weaken one to make a change pass. `test/models/admin/navigation_test.rb` and `test/controllers/admin/navigation_consistency_test.rb` (nav routes resolve; sidebar and dashboard agree), `test/views/admin_view_hygiene_test.rb` (no admin view *or helper* names an undefined class; no inline `style=`), and `test/assets/admin_stylesheet_test.rb` (no hex in admin.css; utility list matches section 4; scoped rules do not silently clobber). The class/style guards scan both HTML attribute form (`class="…"`) and Rails helper form (`class: "…"`), plus escaped markup inside helper strings — earlier versions matched only the first and hid ten undefined classes.
- **SVG motifs** — Reusable partials in `app/views/shared/` (`_atom_marker`, `_diamond_divider`, `_starburst`, `_boomerang`, `_radar_sweep`). Atom marker and diamond divider used in both themes; starburst/boomerang are Living Room only; radar sweep is Silo only.
- **Typography roles** — Outfit (display: headings, stats, nav labels, always uppercase), Space Grotesk (body: paragraphs, buttons, forms), DM Mono (data: metadata, timestamps, status chips, always uppercase with wide tracking).
