# Two Rivers Meetings Transparency Site

## Software Development Plan

------------------------------------------------------------------------

## Purpose

This project builds a public-facing website for residents of Two Rivers,
WI to:

- See upcoming city meetings as early as possible
- Understand what is actually being discussed or decided
- Review past meetings, including minutes and voting behavior
- Hold elected officials and appointed boards accountable

The system ingests official city-published documents (PDFs and HTML),
preserves them as the source of record, and produces clearly labeled,
citation-backed summaries for residents.

AI-generated content must never replace or obscure official documents.

## Meeting Identity and Cancellation

A resolved committee/group plus the exact scheduled timestamp identifies one
meeting. Title changes, cancellation reasons, and replacement source-page URLs
do not create another event. Unknown groups fall back to a normalized body name.
Different starts remain distinct except for a revised time on the same city
detail URL, for the same group on the same Central date. The city reuses URLs
across dates. Neither the date nor the distance between times establishes identity.

Discovery serializes writes for an event and preserves an observed cancellation
when an older non-cancellation listing is encountered again. Cancellation is an
explicit `cancelled` status, not an inference that a past meeting was held.
For existing duplicates, public listings, search, and detail links select the
same canonical record, giving cancellation evidence precedence. Original records
and associations remain stored; cleanup must not discard cancellation evidence
or records with generated images. Cancellation notices override stale summaries
in cards, detail pages, metadata, and sharing. Source documents remain available
under the existing access rules. Historical data consolidation is a separate,
reviewed operation; this change does not delete or reparent existing records. Tracked in GitHub Issues: #139 (https://github.com/AndreRobitaille/TwoRiversReporter/issues/139).

A reviewed empty notice can point to its agenda-backed replacement while
retaining its original time and URL. A cancellation also removes the meeting
from prospective topic coverage and withdraws dependent predictions across
resident pages, search and the API. Preserve the original analysis privately,
the dated meeting record, decisions and official agenda. See the
[December 15 verification and replay](application-map/meeting-notices-2026-12-15.md).

## Generated Civic Images

- High-priority homepage topics and substantive meetings may get AI-generated illustrative images.
- Images are illustrative only, not evidence; official documents and citations remain the source of truth.
- Generated civic images should read like restrained local newspaper/editorial photographs, not cartoons, vector art, AI explainer graphics, or symbolic collages.
- Each generated image should use **one dominant resident-visible physical anchor**. Do not try to represent every agenda item in a meeting image. Prefer concrete scenes residents recognize: streets, curbs, sidewalks, utility poles/meters, homes, parks, lakefront/beach access, public facilities, and other physical civic infrastructure.
- Household-cost or policy issues should be visualized through physical context, not fake paperwork, charts, dollar signs, readable bills, or presentation slides.
- For named/specific local places, facilities, businesses, beaches, parks, or landmarks, avoid full invented stand-ins. Use cropped, non-identifying details and surrounding atmosphere instead. Admin upload override is expected for hard cases where a generated image would look like a fake version of a known local place.
- Topic images are limited to the actual homepage top-six pool and are reused for topic social previews.
- Meeting images are generated only when the structured summary or agenda has enough substantive content; they support the meeting page and social previews.
- When structured highlights exist, the meeting image brief uses only the highest-impact highlight (source order breaks ties). Unrelated items and a mixed meeting headline do not enter that brief. Visual convenience must not displace resident importance. Sex-offender residency-law coverage uses restrained civic-policy context, without implying that a depicted house is an offender's home or presenting the change as pleasant landscaping.
- Admin-uploaded replacements are labeled "Uploaded image". Their variants preserve the complete source with padding, and detail-page images use containment so source maps and legends are not cropped. Generated images retain the "AI image" label.
- Homepage cards render the topic image as a small, fixed side thumbnail beside the text (≈200×134 on the two top stories, ≈104×78 on the wire cards) so the text stays primary; topic descriptions are omitted from these top-six cards, and the thumbnails carry no overlay label. Topic and meeting detail pages show a larger edge-to-edge feature image lifted off the page with a soft drop shadow and a short "AI image" cutline beneath it. Images never dominate — they cue the reader, not lead.
- The `/topics` and `/meetings` index cards also show a thumbnail when one exists. Thumbnails use a fixed **3:2 box** (matching the source aspect, ≈132px wide) so almost nothing is cropped — never long top/side strips. On topic cards the image floats right and the title/headline/footer wrap around it (reclaiming the space above and below); the static topic description is omitted from these cards, matching the homepage. On meeting cards the thumbnail is top-aligned beside the date slab and text. Index image data is batch-loaded via the `LoadsGeneratedImages` controller concern.
- When no image exists, cards and detail pages omit the image entirely with no reserved space. The photo-and-text layouts are gated behind an image-present modifier class, so image-less cards fall back to the plain text layout.
- Provenance is stored. Failed generations retry once with a safer prompt, then fall back. Admins can regenerate, change the prompt, upload a replacement, or disable the image.

------------------------------------------------------------------------

# Foundational Concept: Topics

This application is fundamentally a **civic topic tracking system**.

Meetings are the event stream.\
Documents are the artifacts.\
**Topics are the organizing structure.**

Resident entry is expected to be time-based (upcoming or recent meetings),
but the system must always reveal Topic continuity as the primary
explanatory layer.

Topics represent persistent civic concerns that:

- Span multiple meetings
- Cross governing bodies
- Accumulate motions, votes, deferrals, and disappearances
- Persist over months or years
- Reflect what residents care about

All topic-related modeling, extraction, inference, and presentation must
conform to:

**`docs/topics/TOPIC_GOVERNANCE.md`**

Sex-offender residency restrictions and individual appeals remain trackable
resident concerns. Automated triage cannot block them as routine or low
salience. Citywide changes to the law must be distinguished from individual
relief requests, and receive the resident-impact priority specified by Topic
Governance. Existing editorial blocks require a reviewed data repair; the
automatic guard does not remove historical blocks or blacklist entries.

The homepage uses `resident_impact_score` (1-5), with top stories requiring
at least 4 and activity less than 21 days old. More Stories requires at least 2
and activity less than 30 days old. Both sections order by impact and then recency.
The separate admin `importance` field (0-10) does not control homepage ranking.
All AI impact writers apply the sex-offender minimum through
`Topic#update_resident_impact_from_ai`: 3 for individual cases, 4 for a
documented law rewrite, and 5 for explicit replacement of a citywide residency
prohibition. Recent/upcoming substantive agenda evidence determines the
law-change minimum; old legislation and cancelled meetings cannot keep that
minimum elevated forever. Source titles are interpreted conservatively, and
admin overrides retain their 180-day protection. Headline/interim updates also
raise a missing or too-low rating to the supported minimum. Low-activity
pruning cannot erase these policy or individual-appeal appearances.

If implementation conflicts with Topic Governance, implementation must
change.

Summaries, knowledgebase context, and "What to Watch" features exist to
serve Topic continuity.

------------------------------------------------------------------------

## Guiding Principles

1. **PDFs are authoritative artifacts**\
    HTML is used for discovery and structure. PDFs are the legal record
    of what was published.

2. **Topics are primary; meetings are inputs**\
    Meeting-centric views are projections of Topic continuity.

3. **Progressive enrichment**\
    Meetings and Topics become more useful over time as documents
    appear.

4. **Explainability over cleverness**\
    All summaries must include citations. External research must be
    labeled.

5. **Structural skepticism, not editorializing**\
    The system surfaces patterns without assigning motive.

6. **Single application architecture**\
    No microservices. No SPA. Server-rendered HTML with background jobs.

------------------------------------------------------------------------

## Technology Stack

### Core

- Ruby on Rails
- PostgreSQL
- Server-rendered HTML
- Minimal JavaScript (Turbo/Hotwire only if needed)

### Background Processing

- ActiveJob
- Solid Queue

### Parsing & Extraction

- Nokogiri
- pdftotext / pdfinfo
- Tesseract (OCR)

### Storage

- ActiveStorage (local in dev, S3-compatible in production)

------------------------------------------------------------------------

## High-Level Architecture

City Website\
↓\
Meeting Discovery\
↓\
Document Ingestion\
↓\
Text Extraction + Structuring\
↓\
Topic Detection & Association\
↓\
Summarization (Topic-aware)\
↓\
Resident-Facing Pages

------------------------------------------------------------------------

## Read-only Resident API

Active users can provision named, expiring API keys from Account → API keys.
The authenticated `/api` handbook describes the versioned `/api/v1` endpoints
for all resident content: topic briefings/history/decisions, canonical meetings,
summaries, agenda analysis, official document links, stored transcript text,
committee rosters, public officials, attendance and votes.

API access uses bearer credentials with the same resident-content scope in both
public-access modes. Keys cannot write content or authenticate browser settings
or `/admin/`, including keys owned by administrators. Owner eligibility and key
revocation are checked on every request. Responses exclude internal generation
and account data, use private no-store caching, and bound collection/transcript
reads. Official records remain authoritative.

The two primary bot workflows are update discovery and research. Meeting/topic
lists support inclusive `updated_since` filters and `sort=updated`, with separate
source/analysis timestamps so old meetings with newly available evidence surface.
Search includes resident-visible narrative and agenda analysis alongside official
source text, public topic names and existing body/date filters. Internal generated
fields never influence searches. The authenticated handbook documents both flows.

Users name keys, choose an expiry, see the secret once, and can revoke them.
Admin User Accounts shows provisioned/active counts and key lifecycle metadata
without secrets. Issuance requires fresh browser authentication and matching
session context; lifecycle actions are audited.

See [the client and operator contract](read-only-api.md) and
[the implementation design](superpowers/specs/2026-10-02-read-only-user-api-design.md).

------------------------------------------------------------------------

## Core Domain Model

### Committee

Represents a governing body (city board, tax-funded nonprofit, or external
organization). Normalizes the free-form `body_name` string that the scraper
captures from the city website.

Key fields: - name - slug - description - committee_type (city,
tax_funded_nonprofit, external) - status (active, dormant, dissolved) -
established_on - dissolved_on

Committee descriptions are injected into AI prompts via
`OpenAiService#prepare_committee_context` so the AI understands what each
body does when generating summaries. Descriptions are editable via admin UI.

The Business and Industrial Development Committee and Community Development Authority can share a meeting and minutes. Their separate roll calls establish board attendance. Each recorded motion and ballot keeps one identity. Board pages show decisions attributable to that board, and the shared meeting retains motions whose acting board is unclear.

Related models:
- **CommitteeAlias** — Maps historical/variant names to canonical committee
  (e.g., "Splash Pad and Ice Rink Planning Committee" → "Central Park West
  365 Planning Committee"). Used by the scraper to resolve `body_name`.
- **CommitteeMembership** — Tracks which officials sit on which committees,
  with role, board-specific title, start/end dates, source, source URL, and
  verification time. Manual, official-city, and organization-published roster
  data take precedence over attendance-derived membership.
- **MeetingAttendance** — Per-meeting roll call record. Tracks who was
  present, absent, or excused at each meeting, with attendee type
  (voting_member, non_voting_staff, guest) and optional capacity title.
  Created by `ExtractCommitteeMembersJob` from meeting minutes. It is evidence
  about attendance at one meeting; it is not the highest authority for a
  person's current office or a canonical roster.
- **MemberPosition** — Durable current-office record for City Council and City
  Manager titles. Official city pages supply these positions so elected and
  City Manager labels take precedence over generic Member/Staff labels.

Roster authority and maintenance are specified in
`docs/superpowers/specs/2026-09-03-canonical-committee-rosters-design.md`.

### MemberAlias

Maps name variants to canonical Member records. Used by `Member.resolve`
to consolidate name variations from meeting minutes (e.g., "Council Rep
Adam Wachowski" → "Adam Wachowski", "Brandt" → "Doug Brandt").

Key fields: - member_id (FK) - name (unique)

Admin-managed via `/admin/members`. Auto-created by `Member.resolve` for
unambiguous last-name-only entries.

### Meeting

Represents a single official meeting. Belongs to a Committee (optional).

Key fields: - body_name (historical, as scraped) - committee_id (FK) -
meeting_type - starts_at - location - detail_page_url - status

Resident-facing meeting dates and times use Central Time (America/Chicago),
including daylight saving time. Convert the stored instant to the application
time zone before formatting a calendar date. This also applies to timestamps
selected through other models or SQL aggregates, which may arrive as UTC
`Time` objects instead of a time-zone-aware `Meeting#starts_at`.

### MeetingDocument

Represents any document associated with a meeting.

Key fields: - meeting_id - document_type - source_url - sha256 -
page_count - text_quality - extracted_text

`MeetingDocumentVersion` retains downloaded artifact bytes and their source
URL/type, SHA-256, original document/meeting identity, meeting timestamp,
retrieval timestamp and HTTP Last-Modified value. Publication time remains
unknown unless separately established; HTTP metadata does not establish it.
Versions are collected evidence, not validation of extracted claims. Same-source
identical bytes reuse the retained version; replacement and ordinary document
removal preserve earlier artifacts. Delayed downloads cannot overwrite a newer
fetch or source edit. New bytes upload before the metadata transaction, so a
storage failure cannot publish a missing artifact. A legacy document gains a
version on its next full-byte response; HTTP 304 alone cannot reconstruct
missing historical bytes.

`MeetingDocumentTextVersion` retains each successful PDF/OCR extraction against
its exact retained artifact, including every raw/cleaned page, complete text,
extractor version, quality and extraction timestamp. It records the `extracted`
stage, not reviewed or approved claims. Text versions are immutable and survive
ordinary document removal. The current text pointer is valid only for the current
source version. Pages, full text and pointer publish together; incomplete,
failed or superseded parser work cannot replace a completed extraction.
Unchanged successful inputs reuse the current extraction without another
downstream enqueue; PDF retries preserve completed OCR. Legacy attachments
without retained download provenance remain unversioned until a full-byte fetch
and extraction establish it. No historical text is attributed to new bytes.

`MinutesExtraction` retains source-keyed vote/attendance stages, exact text,
input/prompt/model/rule provenance and complete parsed responses. A stage is
completed extraction, not semantic or human validation. `MinutesPublication`
selects compatible completed stages; a meeting/source lock protects atomic
replacement of the display rows, membership reconciliation and current pointer.
Known votes remain inspectable in a completed stage while attendance is pending.
New vote stages also retain a deterministic `evidence_locations` check against
their pinned `MeetingDocumentTextVersion`. Each motion has an extraction-array sequence
and either exact page/character ranges or an unresolved reason. Excerpts must
occur uniquely after whitespace normalization; missing/repeated passages and
unretained legacy sources acquire no invented location. `located` proves text
occurrence only, not semantic accuracy, identity, eligibility or approval.
Completed checks are immutable with their extraction; preexisting stages remain
unchecked and are not reprocessed merely to fill this field. Stable decision
reconciliation uses retained passages rather than rewritten descriptions.
Explicit votes and absences derived from the matching roll call have different
`Vote#evidence_basis` values; old rows remain `legacy`. Unsupported vote values
are held rather than converted to abstentions.

Stage claims prevent concurrent duplicate dispatch. Completed stages are reused;
changed agenda context invalidates only votes. Global prompt/model changes alone
do not schedule historical extraction. An explicit job with `refresh: true` can
request extraction for changed settings, while retaining completed-input caching
and retry guards. Meeting date/committee context is projected with code without
repeating source extraction, even after global settings change. Invalid
responses allow at most two attempts; uncertain transport outcomes and unfinished
claims are not automatically redispatched. Oversized minutes stop before dispatch
at the existing 50,000-character boundary instead of silently losing the ending.
These are conservative extraction guards, not #238's request/batch/daily spending
ledger. Campaign paid dispatch still requires that full cost contract.

Minutes vote/attendance requests now send the pilot contract's 4,000-token
completion ceiling through the existing AI client. This covers generated output,
including reasoning tokens; it does not count or bound the fully rendered input
prompt or establish a dollar allowance. Each actual job dispatch first retains a
`MinutesRequest` against its extraction and attempt, with the exact messages and
effective parameters. The provider response ID/model, finish reason, available
usage and response body are saved before interpreting the response. Missing usage
remains unknown. These receipts survive PromptRun pruning and source/meeting
removal; finished receipts cannot be edited or removed through the model, and
migration rollback refuses to discard them.
The ceiling is recorded as a request constraint without changing the existing
extraction identity, so introducing it cannot reset old uncertain/claimed work
or completed-input reuse.

A length-limited, filtered or missing-finish response is held as `incomplete`,
even when its partial text parses as valid JSON. It cannot replace published facts
or acquire another automatic attempt from a retry/nightly check. Uncertain
transport or receipt-persistence outcomes remain held; process interruption
leaves the durable dispatched receipt and the claimed stage. Invalid JSON from
an otherwise finished response still uses the existing two-attempt ceiling, with
separate receipts. Completed-input reuse and parallel stage claims continue to
avoid duplicate requests. The following bounded reservation slice builds on
these receipts; neither slice authorizes paid enrichment.

Council-requested minutes work enters through
`CouncilProfiles::ExtractMinutesJob`. Selection permanently requires budget
admission for this meeting's pending and future minutes stages, including
ordinary retry/nightly deliveries. Selection and stage claims share the meeting
lock; a claim inherits the persisted requirement and run inside that transaction,
even when an ordinary worker prepared its input before selection.
Previously unselected meetings keep their
existing ingestion behavior. This is a minutes integration, not app-wide billing.
No automatic trigger selects meetings or creates spending authorization.

An active administrator must explicitly record an immutable daily allowance and
run authorization with request/run limits, request count, concurrent-request and
declared input/output token ceilings, expiry and a prepared request-estimate
batch. Each estimate binds the stage key and digest of the exact rendered
provider parameters, model, supplied input token count, output cap, effective
worst-case rates, count method, pricing reference and check time. These are
approved preflight inputs: the application validates their shape and exact request
binding, but does not yet compute or independently validate token counts or
pricing. Missing or changed estimates pause dispatch. Character counts are not
treated as token counts. Real preflight validation remains a paid-pilot prerequisite.

Admission locks the daily allowance and run, reserves the full estimate using
integer micro-USD arithmetic rounded upward, and commits the reservation with its
request receipt before transport. Separate runs share the same daily allowance;
retries cannot reset amounts, counts or stage attempts. Budget-paused work keeps
its source and attempt allowance. A received response releases the run's
concurrency slot, but the full reserved amount remains charged to the allowance,
even when reported usage is smaller. Unknown transport/process/persistence
outcomes retain both amount and slot. No automatic refund, settlement, recovery,
day rollover or new budget is implemented. Authorizations/reservations remain
retained through source or actor removal; migration rollback refuses to discard
spending history.

Completed stages and independent deterministic republication continue without
budget admission or new calls, including after revocation. The existing nightly
sweep can requeue budget-paused work but cannot supply a new allowance or reset
attempt limits. Operational evidence is persisted in stages, processing state,
reservations and receipts; aggregate displays and recovery controls remain open.
See [reservation verification](application-map/council-spend-reservations-2026-11-07.md).
Authorized paid-pilot budget remains zero.

The existing nightly repair sweep checks missing/changed stages and recovers
missing PDF extraction triggers. It does not reprocess untouched completed legacy
rows merely because this change is deployed. No new schedule is introduced.
Legacy text can be staged coherently with explicit `legacy_text_projection`
provenance; it is never relabeled as a retained original artifact. Existing
summary grounding omits old structured motions while current facts are pending.

`CouncilDecision` now provides an opaque durable ID independent of replaceable
`Motion` rows. Immutable `CouncilDecisionObservation` rows retain each projected
motion's raw extraction, original sequence, exact agenda context, checked passage
and identity-rule version. Both tables participate in the existing publication
transaction. Exact unique excerpt/sequence/context correspondence can reuse an
identity; changed ordering, ambiguous passages, unknown locations or unmatched
revisions retain an unresolved observation and possible prior identities instead
of guessing. Relative page/character locations are compared independently of the
provider's array order, so unchanged output ordering cannot hide reordered source
passages. The first supported evidence can establish identities when older
publications had none; those older unresolved observations remain unmapped.
The initial identity and later correspondence are not fact approval:
all observations remain `extracted`. Replaced agenda row IDs do not change the
captured textual context. Member aliases remain the one person-identity system.

Person merges deduplicate votes only when their value and evidence basis agree,
and attendance only when status, attendee type and capacity agree. A disagreement
refuses the whole merge and preserves both records; it is not resolved by choosing
the target person's value. Source associations reload before comparison so a
previously loaded member cannot conceal a newer conflict. The existing admin
member page displays the refusal.
Compatible merges retain the source name as an alias, so cached minutes
reprojection keeps the surviving person while retaining original raw names,
decision observations, identity reviews and topic evidence. This does not approve
the facts or add vote/attendance correction controls. Membership/office conflict
rules and concurrent person-merge/publication coordination remain separate work.

A decision's current observation comes through `CouncilDecisionAssignment` for
the meeting's current published vote stage; it never falls back to a superseded observation. An unresolved change
can therefore withdraw that current reference while unrelated decisions advance.
Original observations and opaque IDs survive source/meeting removal. Existing
Motion rows link to their observations; public routes/API fields remain unchanged.
Topic motion-evidence references are described below. Cached projection upgrades
run with code through the existing nightly/job paths, without re-extraction.

`CouncilDecisions::ResolveIdentity` is the internal correction entrypoint. An
active administrator can assign a retained observation to an existing decision,
introduce a new identity, or withdraw an assignment. `CouncilDecisionCorrection`
keeps the actor snapshot, timestamp, reason, before/after identities, prior review,
request key and retained source/basis references. The raw extraction is immutable;
identity review does not validate its factual interpretation. No browser control
or HTTP endpoint for this service is introduced by the foundation.

Reviews and publication serialize on the meeting/source locks. A request key is
idempotent, an expected prior correction rejects stale edits, and stage/decision
uniqueness prevents two observations sharing one current identity. Reprocessing
the same retained source and raw observation carries an applicable correction.
Review updates equivalent retained observations together, including cached stages,
and audits their before/after mappings. Restoring an older extraction cannot
revive a superseded mapping for the same evidence. A historical identity collision
holds both affected assignments instead of selecting one silently.
Changed source, changed extraction, or ambiguous correspondence retains explicit
conflicting review references and no current identity until resolved. Those
conflicts survive later versions; a subsequent review records which conflicts it
resolves. Supported unrelated evidence continues. All reconciliation uses code.

`Motion#council_decision` and `CouncilDecision#current_observation` read effective
assignments. An observation's original `council_decision` remains its extracted
identity basis; it must not be treated as the current reviewed assignment.
`CouncilDecision#extracted_observations` preserves that original history separately
from its effective observation history. Future claim manifests must include the
assignment's correction/conflict references as well as the extraction version.
Audit records survive actor/source/meeting removal. Migration rollback refuses
to drop tables containing reviewed identity history.

Topic motion-outcome events now pin their retained decision observation instead
of relying on a replaceable Motion ID. Distinct decisions at the same meeting
remain separate events, including when their outcomes agree. Code-only replay
and projection repairs reuse the event and update its canonical meeting date;
new extraction observations create separate historical events. The event's
effective decision follows the observation's audited identity assignment while
its original extracted source remains unchanged.

Summary inputs carry each event's ID and its observation, opaque decision,
source/text version and extraction-provenance references. Review actors and
private reasons are excluded. These identifiers are internal provenance, not
public citations or a claim of factual validation.

Per-meeting summary and rolling briefing inputs select only motion events whose
observation still has a current published motion, matching outcome/date and a
current link to that topic. Topic merges retain both histories and include each
current motion once. Exact live legacy references can acquire an observation
link during ordinary continuity work; missing legacy motions are not guessed or
backfilled. Topic locking serializes event creation; merges lock both topics in
a fixed order before moving history, so an in-flight event cannot be missed.
These are reference and
projection checks, not factual validation or proof that a project was completed.
Existing stored narrative withdrawal and dependencies of other lifecycle signals
remain follow-on work. No new generation trigger or schedule is added.

These are bounded evidence-foundation slices of #236. The correction review UI,
vote/attendance value corrections, dependent-claim migration, explicit motion/amendment
relationships and budgeted incremental generation remain follow-on work.
Public full-record readers still use the mutable display rows; migrating full record
queries to retained evidence and complete service-period denominators remains
separate work. Existing citation resolution still rejects changed source versions.
See the [bounded pilot source check and contract](superpowers/plans/2026-11-07-council-evidence-pilot.md).

### Topic (Foundational)

Represents a long-lived civic concern.

Key fields: - canonical_name - slug - status (active, dormant,
resolved) - first_seen_at - last_seen_at - description
(AI-generated, admin-overridable) - description_generated_at

Topics must: - Support aliases - Support sub-topics - Track cross-body
continuity - Derive status from agenda recurrence + resolution signals

### AgendaItemTopic (Join)

Links agenda items or meeting events to Topics.

### MeetingSummary

AI-generated content grounded in documents and Topic context. Uses a
single-pass architecture: `analyze_meeting_content` produces structured
JSON stored in `generation_data` (headline, highlights, public_input,
item_details). The meeting show page renders directly from this structured
data. The `content` (markdown) field is a legacy fallback for summaries
without `generation_data`.

------------------------------------------------------------------------

## Ingestion Workflow

1. Discover meetings
2. Parse detail pages
3. Download documents
4. Extract text (classify quality)
5. Parse packet HTML (if available)
6. Associate agenda items to Topics (initial extraction from agenda)
7. Update Topic continuity metrics
8. When minutes PDF arrives (weeks/months later): re-extract topics with
   minutes context (prefers minutes over packet text; additive — existing
   associations preserved)

------------------------------------------------------------------------

## Topic Granularity

The extraction prompt classifies agenda items into **categories**
(Zoning, Infrastructure, Finance, etc.) and **topic tags**. Categories
describe process domains; topic tags must name specific civic concerns.

**Category names are never valid topic names.** They are blocked in
the `TopicBlocklist` and the extraction prompt explicitly forbids them.
A topic must be specific enough to tell a coherent story over time.

| Level | Example | Valid topic? |
|-------|---------|-------------|
| Category (too broad) | "zoning", "infrastructure", "finance" | No |
| Civic concern | "conditional use permits", "city budget", "street paving" | Yes |
| Hyper-specific | "123 Main St survey map" | No |
| Routine/one-off | single plat review, standard license renewal | Not topic-worthy |

**The test:** "Would a resident follow this topic across multiple
meetings?" If the answer only makes sense for a specific concern within
the category, name that concern. If the item is routine, it's not
topic-worthy.

### Cleanup tools

- `bin/rails topics:seed_category_blocklist` — adds all category names
  to the blocklist (idempotent).
- `bin/rails topics:split_broad_topic[name]` — re-extracts agenda items
  from a named broad topic. Each item is re-classified into a specific
  topic or marked not topic-worthy. New topics go through normal triage.

------------------------------------------------------------------------

## Topic Descriptions

Topics have short (~80 char) descriptions displayed on topic cards and
detail pages. These are auto-generated by AI and periodically refreshed.

### How descriptions are generated

`Topics::GenerateDescriptionJob` uses `Ai::OpenAiService#generate_topic_description`
with the `LIGHTWEIGHT_MODEL` (gpt-5-mini) to produce a one-sentence scope
description. The prompt is tiered:

- **3+ agenda items**: Activity-informed — AI reads item titles/summaries
  and describes what the topic covers based on observed activity patterns.
- **Fewer than 3**: Broad civic-concept — AI writes a general description
  of the civic topic without anchoring to specific events.

Guardrails: max 80 chars, scope not event, no addresses/names/dates,
plain neighborhood language.

### When descriptions are generated

- **On approval**: Automatically enqueued when a topic is approved
  (via TriageTool auto-approval, admin single approve, or admin bulk approve).
- **Weekly refresh**: `Topics::RefreshDescriptionsJob` runs every Monday
  at 3am (config/recurring.yml). Regenerates descriptions older than 90
  days and generates missing ones.
- **Manual backfill**: `bin/rails topics:generate_descriptions` processes
  all approved topics with missing descriptions synchronously.

### Admin override

If an admin manually edits a description in the admin form,
`description_generated_at` is set to nil. This permanently prevents the
refresh job from overwriting it. To re-enable AI generation for a topic,
set `description_generated_at` to a past date or clear the description.

### Key files

- `app/services/ai/open_ai_service.rb` — `generate_topic_description` method
- `app/jobs/topics/generate_description_job.rb` — per-topic generation
- `app/jobs/topics/refresh_descriptions_job.rb` — weekly sweep scheduler
- `lib/tasks/topics.rake` — `topics:generate_descriptions` backfill task
- `config/recurring.yml` — schedule entry

------------------------------------------------------------------------

## Topic Lifecycle

Topics move through states based on observable signals:

- **Active** -- Appears on recent agendas or under active discussion
- **Dormant** -- No recent activity but historically significant
- **Resolved** -- Formal decision reached (vote, ordinance adoption,
    abandonment)
- **Recurring** -- Previously resolved but resurfaced

Status derivation must: - Prefer agenda anchors - Treat disappearance
without resolution as meaningful - Avoid assuming resolution without
evidence


## Meeting Evidence Preservation

Recap generation retains the available official packet, or the agenda when
no usable packet is available, alongside minutes and recording context.
A transcript upload must not remove official proposal evidence or its
supported PDF-page citations. Prefer the packet PDF over a duplicate HTML
wrapper with no extracted text. Packets establish proposed business and
background; only the current meeting's minutes, recording, or verified
motion context can validate current motions and vote tallies. Earlier
minutes included inside a packet cannot validate the current meeting's vote.

Recording captions support preliminary, attributed paraphrases, not direct
quotations in published reporting. Retain recording provenance in structured
data and the page's recording attribution; do not repeat whole-recording
links as inline citations for individual entries. Keep verified official
document citations beside detailed reporting, labeling packet/agenda links
as proposal/background material. Key Decisions cards omit
source citations and may link to their detailed agenda entry using an
explicit shared `agenda_item_id`. Show that link only when the ID belongs
to this meeting and identifies exactly one rendered detail. Older summaries
without this relationship have no inferred navigation link.

Meeting analysis receives the complete source text, including the full
supplementary transcript when minutes are available. It must not silently
discard the end of a recording to meet a character budget. An input that
exceeds the model's context must fail rather than publish a partial recap
as though it covered the whole meeting.

Meeting analysis receives the meeting's substantive agenda IDs and exact
contextual titles. Each item detail carries its matching `agenda_item_id`.
Structured `motion` details preserve verified mover, seconder, named no
votes, and recorded absences through the topic pipeline.
Motion identities and numeric tallies carry supporting source excerpts;
validate those excerpts before passing the fields downstream. Accept the city's
explicit "motion made by" / "seconded by" wording and uniquely identifying
initials, keeping adjacent mover/seconder clauses separate. Participant
rosters provide spelling, not an unnamed speaker's role. A collective
voice vote does not establish a numeric tally. Item summaries remain
factual, with attributed arguments rather than inferred vote motives.
Topic summaries, rolling briefings, and hollow-appearance pruning resolve
these IDs only within that meeting. Older summaries fall back to
unambiguous normalized titles. Invalid IDs and conflicting entries do not
establish a match. Missing analysis is not evidence that a substantive
agenda item was routine and must not erase its topic appearance.

Recording-based outcomes remain preliminary. Preserve the actual meeting
body, including a work session where action occurred; do not infer whether
action occurred or was legally valid from the meeting label. Report final
motions and announced outcomes, and omit a vote tally when captions cannot
establish it. Approved minutes retain their source authority.
When analysis combines minutes and a recording, topic context retains
both source identities and the item's actual validated citations. Recording
observations must not be attributed to minutes that do not record them. Per-meeting continuity excludes later status
events; rolling briefings retain subsequent meeting history.

------------------------------------------------------------------------

## Summarization Rules

Summaries must:

- Separate document-grounded claims from background context
- Cite packet pages or meeting pages when possible
- Use verified knowledgebase facts only
- Never infer motive
- Surface recurrence and deferral patterns
- Never publish a vote tally whose counts add up to more than the seated
  members of the body. If a count from a recording is impossible or unclear,
  state the outcome without a count. Do not call the vote unanimous unless
  the source says so.

Topic-aware summaries should: - Reference prior relevant meetings -
Indicate duration of issue - Note governing body progression (committee
→ council)

### Editorial Voice

All resident-facing summaries use a neighborhood-reporter voice:

- **Skeptical of process and decisions, not of people.** Question what's
  being done and why. Don't name-and-shame or ascribe bad intent.
- **Editorialize early.** Casual residents can't connect the dots
  themselves — the summary does that work for them.
- **Plain language.** Translate jargon ("general obligation promissory
  notes" → "borrowing"). Write for phone scanners, not policy wonks.
- **Resident impact first.** Cost, timeline, who's affected, what
  changes in the neighborhood — this is what people care about.
- **No procedural noise.** Motions, seconds, and roll-call details
  belong in Key Decisions, not in narrative summaries.

### Summary Generation Architecture

**Topic summaries** (per-meeting `TopicSummary` and rolling
`TopicBriefing`) use a **two-pass** architecture:

**Pass 1 — Structured Analysis** (`analyze_topic_briefing` /
`analyze_topic_summary`): the default model tier with `response_format: json_object`.
Produces structured JSON with editorial analysis, factual record, civic
sentiment, continuity signals, and resident impact scoring (1–5 scale).
Knowledgebase context is included here to inform analysis.

**Pass 2 — Markdown Rendering** (`render_topic_briefing` /
`render_topic_summary`): the default model tier takes the Pass 1 JSON and renders
resident-facing markdown. Produces two distinct sections:

- **Editorial** ("What's Going On"): 100–200 word prose. Analytical,
  skeptical, no inline citation IDs. Reads cleanly as narrative.
- **Record**: Chronological bullet list. Each bullet ends with meeting
  name and date in parentheses (not internal IDs). Factual only.

October 24 owner clarification: a topic with substantial background about
connected events must explain that account in the existing **The Story**
section. When an approved manual knowledge note explicitly requests a connected
account, the displayed `editorial_analysis.current_state` may contain 4–5 short
paragraphs, about 300–425 words. Other topics retain the short default even if
their chronology is long. The rendering pass must preserve the longer account
when present. This changes narrative depth, not page structure or the boundary
between background analysis and the meeting-based factual record.

Internal structural categories (Factual Record, Institutional Framing,
Civic Sentiment) exist in the analysis JSON but are **never exposed** in
rendered output. The rendering pass synthesizes them into unified
editorial prose.

**Meeting summaries** (`MeetingSummary`) use a **single-pass** architecture:

`analyze_meeting_content` produces structured JSON stored in
`generation_data` with fields: `headline`, `highlights` (key takeaways
with vote/citation annotations), `public_input` (resident comments),
and `item_details` (per-agenda-item analysis with decisions). The meeting
show page renders directly from this structured data. The legacy two-pass
flow (`analyze_meeting_content` → `render_meeting_summary`) is preserved
for backward compatibility but `SummarizeMeetingJob` no longer calls
`render_meeting_summary`.

### Citation Rules

- Each meeting analysis records a catalog of the actual supplied documents,
  their versions, and supported locations. References are validated before saving.
- PDF pages require real page extractions supplied to the analysis; transcripts
  never acquire invented pages or timestamps. Whole-source references are allowed
  and identified explicitly when precise locations are unavailable.
- Minutes and supplementary recordings retain separate attribution.
- The shared citation resolver derives trustworthy labels/URLs for HTML and API;
  ambiguous legacy labels stay unresolved and never select an automatic PDF fallback.
- Topic contexts, per-meeting topic summaries, and rolling briefings preserve
  structured references and source versions. Model labels and URLs do not override them.
- Rolling briefing record prose cites meeting names: `(Council, Feb 18)`.
- Internal IDs (e.g., `[agenda-309]`) are never shown in resident prose.
- Existing reporting may receive a bounded, idempotent citation-only repair only
  when retained input proves source identity, without AI regeneration or official
  motion/vote writes. See `docs/operations/citation-provenance-repair.md`. Tracked in GitHub Issues: #142 (https://github.com/AndreRobitaille/TwoRiversReporter/issues/142).

### Three-Tier Briefing Pipeline

See `docs/plans/2026-02-21-topic-briefing-architecture-design.md` for
full design. Summary:

| Tier | Trigger | AI Cost | Output |
|------|---------|---------|--------|
| `headline_only` | Future meeting scheduled | None | Derived `upcoming_headline` |
| `interim` | Agenda/packet added | 1× gpt-5-mini | Updated `upcoming_headline` + upcoming note<br>Tracked in GitHub Issues: #66 (https://github.com/AndreRobitaille/TwoRiversReporter/issues/66). |
| `full` | Minutes published | 2× configured analysis tier | Full editorial + record + `headline` + `upcoming_headline` |

------------------------------------------------------------------------

## Knowledgebase + Contextual Summaries

Purpose: Provide relevant historical and structural background without
overwhelming prompts.

Constraints:

- Only verified facts may appear in resident-facing summaries
- Sensitive relationships must be gated
- Stance tracking limited to public commenters
- Retrieval must be capped and relevance-scored

Integration: KB context is fed into Pass 1 (analysis) of the two-pass
pipeline via `Topics::SummaryContextBuilder`. It informs editorial
analysis but is distinguished from document content in the prompt.

------------------------------------------------------------------------

## Public Website Structure

### Home

The approved April 10 newspaper homepage supersedes the earlier What Happened /
Coming Up cards and weekly meeting tables. Top Stories and Wire entries link to
the topic they describe. Next Up links to the upcoming council meeting or work
session. Browse All Topics and All Meetings remain direct escape links.

Selection uses resident impact then recency, with the thresholds described
above. See `docs/superpowers/specs/2026-04-10-homepage-redesign-design.md` for
zone layout, navigation and empty-state intent; the Generated Civic Images
section governs current image/description treatment. Historical designs remain
in the repository. Owner clarification, October 11, 2026 (#171): preserve the
quiet message for no top stories, omit empty Wire/More Stories, and keep Next
Up and broad navigation visible.

### Meeting archive experiment — October 24, 2026

Owner direction is to make bounded SEO/AEO bets and measure outcomes without
requiring proof of the original crawl-delay cause. [Experiment #210](https://github.com/AndreRobitaille/TwoRiversReporter/issues/210)
adds a permanent archive linked from Meetings. `/meetings/archive` groups
nonempty months by year; `/meetings/archive/:year/:month` lists past canonical
meetings in local time, newest first, with date, meeting body and cancellation
state. Each month has links to adjacent available months and both directories.
Months with over 50 meetings continue through crawlable `/page/:page` paths,
each with its own canonical URL. Unknown/empty months and invalid pages return
404; the explicit first-page path redirects to the base month.

The archive contains only these public meeting facts for every audience. It
does not render analysis, excerpts, document links or topic aggregations, and
does not change access to destination pages. Existing sitemap contents and
crawler verification stay unchanged. No data migration, regeneration, external
notification or new paid AI call is part of this experiment. Search outcomes
and resident usefulness are judged separately at 2, 4 and 8 weeks after an
explicitly authorized deployment. See the [experiment and QA record](application-map/search-experiments-2026-10-24.md).

### Topic Page (Primary Lens)

Inverted pyramid with the adaptive per-section visibility matrix in
`docs/superpowers/specs/2026-04-10-topic-page-overhaul-design.md` (Section
Visibility Rules Summary). That specialized matrix supersedes the earlier
all-sections-visible description. Missing Watch/Story text or linked decisions
hides the relevant section; Coming Up can show the typical-committee fallback.
Record remains visible, with a contextual empty state for a topic without history.

| # | Section | Data Source |
|---|---------|-------------|
| 1 | Header | `topic.name`, `.description`, lifecycle badge, freshness badge |
| 2 | What to Watch | `generation_data.editorial_analysis.what_to_watch` (warm callout) |
| 3 | Coming Up | Future meetings with this topic (card grid) |
| 4 | The Story | `generation_data.editorial_analysis.current_state` + process concerns |
| 5 | Key Decisions | Motions with vote breakdowns |
| 6 | Record | `generation_data.factual_record` (timeline layout: date left, event right) |

Briefing content renders from **structured pass 1 JSON** (`generation_data`)
instead of pass 2 markdown. Markdown fields are fallbacks for briefings
without `generation_data` (e.g., `headline_only` tier).

### Meeting Page

Inverted pyramid with the current conditional sections and legacy/agenda-only
branches preserved (owner clarification, October 11, 2026, #171). The section
catalog below does not require every section to render for every meeting.
Structured Public Input retains its empty message; empty highlights/items
and absent or legacy reporting keep their existing conditional presentation.

| # | Section | Data Source |
|---|---------|-------------|
| 1 | Header | Meeting date, body name, committee link, meeting type badge |
| 2 | Headline | `generation_data.headline` (one-sentence meeting summary) |
| 3 | Highlights | `generation_data.highlights` (key takeaways with vote/citation annotations) |
| 4 | Public Input | `generation_data.public_input` (resident comments at the meeting) |
| 5 | Agenda Items | `generation_data.item_details` (per-item cards with decisions and analysis) |
| 6 | Topics | Topic cards split into Ongoing (2+ appearances) and New This Meeting |
| 7 | Documents | Official PDFs and originals |

Meeting summary content renders from **structured single-pass JSON**
(`generation_data`) instead of two-pass markdown. The `content` (markdown)
field is a fallback for meetings without `generation_data`.

**Issues in This Meeting** — topic cards split into two subsections:
- *Ongoing*: topics with 2+ meeting appearances ("These issues have
  come up across multiple meetings. Click any for the full picture.")
- *New This Meeting*: topics appearing for the first time
- Reuses the standard `_topic_card` partial (same cards as homepage
  and topics index) for consistent navigation
- Only shows approved topics; skips section entirely if none exist

### Committees and Members Pages

`/committees` is the directory of governing bodies. Each body’s page introduces
its role, offers its full description when available, and puts a compact roster
of current members above recent topics. Boards, commissions, and other groups
use a single column. The election sidebar belongs to the City Council.
Member pages show the person's current public memberships, attendance, and
voting record.

Where a meeting roll call or topic Key Decisions section already displays a
voter's name, the name links to that stored member's profile. Links use the
vote's member identity and inherit the existing reporting access boundary.
This navigation is generated from records; it needs no per-page publishing
and does not certify the extraction or approval status of the source minutes.

**Planned member-page enrichment — direction agreed November 7, 2026:**

Owner scope correction, November 8: choose work by whether it helps a resident
understand a specific promise, meaningful action, practical effect, or issue
outcome. State the demonstrated reading obstacle or materially misleading result
before expanding implementation. A missing detail alone is not a priority.
Use the existing attendance record; exact arrival/departure tracking is optional
and is not a delivery requirement. PR #306 is deferred outside the delivery stack.
Retain source links and plain coverage limits without turning completeness into
a new project. The [resident-value rule](../AGENTS.md#choose-work-by-resident-value)
and #234's bounded acceptance govern the older detailed proposals below.

Extend the existing `/members/:id` pages into year-round records of each
official's priorities, actions, and progress over time. Build on current
attendance and vote tracking with a shared, automatically maintained profile.
AI extracts and relates sourced evidence and generates cited explanations;
deterministic jobs validate identities/references, calculate metrics, and refresh
affected records as new evidence arrives. Routine operation must not depend on
hand-written profiles, per-page publishing, or approval of every routine update.
Manual work supplies difficult sources, corrects errors, and resolves ambiguity.

During election season the homepage links directly to the election section on
the Council page. Show the election year, its fixed timeline and the three
incumbents whose terms end that year. Switch to the next group one week after
Election Day. Link to the City Clerk for the official ballot. Council agendas and minutes
may never identify the full field. Compare each incumbent’s dated campaign
positions with their work during the term. Any current campaign information
needs its own source and election year, for challengers and incumbents alike.
Follow the [election-time guidance](ELECTION_FEATURES.md) as voter questions
change from the signature period through Election Day.

For a resident asking “Should I vote for this person?”, link a specific earlier
position to the member’s recorded work on that position, including contrary
action or a losing vote when documented. Show what the Council decided and what
happened to the issue as distinct facts. When the record leaves a question open,
say so. The reader decides what those examples mean for their vote.

The next election cohort is the initial rollout scope. Expected
manual inputs are locating the HTR candidate-profile article and preparing
voter-forum transcripts outside the website. Source intake should extract evidence
for all relevant members from one supplied article or prepared transcript.
Formal-conduct coverage is limited to documented complaints and findings.

For the three seat holders featured in the current election guide, use the
[election profile layout](ELECTION_FEATURES.md) with direct access to the full record.
The Tuesday 11 p.m. Central discovery run checks all sitting members with a verified
term and tracked promises. It searches Council and committee minutes and may
synthesize changed evidence once per member within the standing Council allowance.
Show each finding with the member's action, its material effect or the remaining
evidence gap, and the sources. Use the documented thresholds for the overview tone.

Year-round layout direction (November 8, 2026): the ongoing service, attendance and
voting record is primary. Campaign context belongs in a secondary desktop column
and follows the main record on phones, with a direct jump link. Additional votes
start collapsed and remain available through a native disclosure. Keep the same
sourced reporting in the HTML for permitted readers and verified crawlers: the
audience also receives civic information through Google Search and its AI results.

For campaign comparisons, start with the campaign sources. Show each distinct
proposal or observable policy position that matters to residents once per election.
Keep alternative rules separate, preserve conditions, and label priorities and
positions in the candidate’s own degree of commitment. General aspirations and
personal qualities remain in the original interviews and stay out of the resident lists. Open the first position and let
readers expand any others independently. Each comparison links its campaign
sources. The source disclosure contains the statements behind the retained positions. Use a small white inset panel and side rule to separate the saved
position from its dated campaign sources; these summaries are paraphrases, not
verbatim quotations. Keep qualifications and deadlines beside the position.
Remove the redundant Follow this issue control. Keep the original questions and source links for those positions available on demand.

**Campaign-to-action comparison boundary:** an approved topic association alone
must not place a vote beneath a campaign position. The owner identified the
water-user proposal versus sewer-charge ordinance as a misleading pair, even
under the Related Council votes heading. The source sidebar therefore does not
render automatic topic-based vote pairs or their Council results. Existing votes
remain in the main record. A comparison needs a supported relationship
between the specific statement and decision, not merely their shared topic;
that analysis must be shared across members and reused for unchanged inputs.
The initial comparison slice may display a directly relevant recorded motion
beside the exact matched statement, with an explanation, supporting minutes
passage, member vote and separate Council result. An opposing motion can also
be relevant; relevance itself is not a finding of consistency or a promise grade.
Do not fill missing comparisons with broader topic votes or infer inaction from
an empty result. Broad priorities, advocacy, opportunity/coverage assessments,
contradiction highlights and issue completion remain separate unfinished work.
Cache both accepted and rejected comparisons. Share meeting text across members,
compare only new statement/decision evidence, and reuse results after metadata-only
corrections. New evidence queues the bounded stage; missed-work checks use existing
nightly campaign recovery. Exact request allowances must precede paid calls.

The comparison jobs use the same consolidated positions as the member page.
They can find several decisions on one position, reuse a saved comparison from
any repeated mention, and check each alternative in a compound answer separately.
A missing campaign topic tag can be recovered from a distinctive term in an
approved topic or a specific phrase in the decision. Publication still requires
a source-supported connection. Changes to these comparisons reuse stored votes,
official minutes, attributed actions and issue updates. Check the cost of any
new comparisons over the covered dates before considering a meeting backfill.

The existing 11 p.m. discovery run and newly published minutes recaps or packet
analyses also check the positions against developments reported in those sources.
Project funding, loss of funding, resident questions and a city purchase can
matter to a position even when the member made no motion. Use the saved analysis
to locate the passage and the official document to substantiate the published
finding. Label a city or committee outcome separately from the member’s own work.
Use the authorized source dates and budgets for new comparisons. An unchanged
passage and position reuse their comparison, including a rejected connection.

For older sources awaiting consolidation, issue navigation reuses approved topic links and existing impact scores;
repeated campaign mentions do not increase priority. Prefer a saved written-source
summary before longer forum records for the initial position, while preserving
distinct claims in Campaign sources. Vote history does not determine which
campaign issues appear. This layout introduces no generation step.
When no approved issue links exist, retain the statement-list fallback.
When a specific decision match is available, show its actual saved statement as
the initial position instead of repeating both it and the generic issue summary.
Keep the open panel short: at most two decision rows with a readable title,
member vote, separate Council result and date. Put explanations, full formal
titles, exact motions and minutes passages behind one Supporting details
disclosure. Additional matched positions remain available in a closed disclosure;
the source section contains the statements and citations behind the retained positions. Readability
changes must reuse saved evidence without another AI call.

Use the independently assessed topic importance for normal ordering. A major,
specific campaign promise may additionally warrant a highlight when direct
evidence shows a contrary action or no matching action in the available record.
The Airbnb-regulation example illustrates this exception; it is not a keyword
rule or a conclusion about any candidate. Such highlights need the actual
promise, relevant decisions and coverage together. Coarse statement-type labels
or rhetorical emphasis alone do not establish importance, contradiction or
inaction. Direct matching and these highlights remain subsequent work.

For a retrospective covering the full three-year term, a specific promise with
neither fulfillment nor measurable work toward it is a broken promise. Measurable
work includes a proposal, documented advocacy, or voting for the promised action
even when other members defeat it. One motion can fulfill a promise to
introduce a measure, while one or two minor
votes over three years can fall short of promised sustained action. Repeated,
substantive work can uphold a commitment to pursue a measure even if it loses.
Establish the relevant term's coverage and review non-vote activity before
making the absence finding; an empty match list or the current partial backfill
does not establish it. Broad aspirations are not specific promises.

Prepared forum requests retain the complete supplied transcript in one shared
analysis for all candidates. The initial whole-source boundary is 100,000
characters; forums over 50,000 characters declare a 32,000-token response ceiling
to preserve full answers and their conditions. Articles retain their 50,000/8,000
limits. These are request boundaries, not spending authorization or proof of
provider accuracy: each paid request still needs an exact estimate and approved
allowance covering its actual output ceiling. Oversized sources and incomplete
responses remain retained without publishing partial results. See
[full-forum verification](application-map/full-campaign-forums-2026-11-08.md).

The real forum pilot also fixes the campaign response contract: answers require
literal `question`, `passage`, and `statements` keys, with reviewed speaker labels
used for attribution. Invalid response structure is retained as failed work,
not a completed extraction. Shared issue-matching context is bounded at 150,000
characters to accommodate a complete forum's statements and the existing topic
catalog; the separate request budget and 8,000-token response ceiling still apply.
See [pilot validation](application-map/campaign-forum-pilot-2026-11-08.md).

The proposed page centers on **what they said → what they did → what happened**,
with a term selector, cited overview, public-issue timelines, attendance, full
decision history, peer/staff comparisons, formal-case history, and source coverage.
Reuse nightly meeting discovery and document-change detection; refresh affected
profiles from validated evidence changes, with scheduled reconciliation for
missed updates and older records. Prove this loop on one multi-candidate campaign
source and a small meeting sample before expanding the shared April 2024 backfill.
Reconciliation belongs in existing nightly processing; do not add an hourly
schedule or periodic AI rewrites. Reuse source analysis across members, skip
unchanged work, coalesce relevant changes, and enforce explicit spending/retry
limits before paid generation. Attendance and comparison arithmetic use code.
Profile issue history reads the existing published minutes agenda summaries,
topic links and source citations. This adds no AI requests or copied extraction
records. Recurring profile source extraction does not admit minutes, including
under an older allowance that listed them. Retained supplemental evidence and
its specific campaign comparisons remain usable; saved generic summaries do not
automatically become statement/action matches. Explicitly selected packet
recommendations and bounded manual missing-fact work remain separate. See
[saved-analysis reuse checks](application-map/council-saved-history-2026-11-08.md).

Live source admission must explicitly identify committees, document types and a
source-specific start date; an older campaign-comparison allowance cannot enable
historical packet or minutes processing. These sources use the same monthly,
daily, request, concurrency and retry limits, with no default allowance. Existing
nightly processing recovers missed updates. See [registered live-source checks](application-map/council-live-sources-2026-11-08.md).


The bounded recommendation implementation compares independently recorded yes/no
votes only against the same full unchanged proposal and an explicitly attributed
pre-decision recommendation. It keeps named managers, staff and advisory bodies
separate; changed wording, extra conditions, amendments and uncertain timing stay
unresolved. New recommendations share the issue/action source request, while old
completed analyses remain cached. See [implementation and verification limits](application-map/council-staff-recommendations-2026-11-08.md).


See the [member-profile planning proposal](superpowers/specs/2026-11-07-council-accountability-design.md)
for proposed page contents, sources, update cadence, release sequence, and
remaining decisions. [GitHub parent #234](https://github.com/AndreRobitaille/TwoRiversReporter/issues/234)
links the milestones, implementation issues, and documentation review.
This records product direction, not shipped behavior;
detailed metrics, validation rules, and implementation still need pilot validation
and verification under the existing source and governance contracts.

**Layout:**

- Committees grouped by type: City Government → Tax-Funded Organizations
  → Other Organizations. City Council always first within city type.
- Each committee type section has a heading and one-line explanation of
  what that type means (elected vs appointed vs independent).
- Each committee shows its full description and up to 5 recent topic
  pills (linked to topic pages) under "Recently working on:".
- Committee pages sort chair, vice chair, current council members, then other
  members alphabetically by last name.
- Public rosters omit staff and non-voting memberships.
- A member name links to the member show page.

**Badges and titles:**

- **"Elected by voters"** — shown on the City Council committee header.
- **City Council President / Vice President / Member** — derived from the
  official City Council roster and stored as a current `MemberPosition`.
- **City Manager** — derived from the official City Manager page and stored as
  a current `MemberPosition`, never inferred from attendance capacity.
- **Board officer titles** — derived from canonical roster
  `CommitteeMembership.position_title` where available.
- **Chair / Vice Chair / Secretary** — falls back to
  `CommitteeMembership.role` when no source-specific title exists.

Display priority is board-specific title, then durable current office, then a
generic Member label. Current council and City Manager titles therefore take
precedence over generic Member/Staff classifications.

**Key files:**

- `app/controllers/committees_controller.rb` — loads current public rosters and
  current council-member context.
- `app/services/canonical_rosters/` — official and organization roster sources,
  validation, synchronization, and known evidence-backed corrections.
- `app/services/committees/membership_reconciler.rb` — attendance-derived
  fallback for bodies without canonical coverage.
- `app/models/member_position.rb` — durable official-title model.
- `app/views/committees/index.html.erb` and `show.html.erb` — directory and
  current committee roster.
- `app/views/members/show.html.erb` — individual member voting record.

Canonical sources currently cover City Council, City Manager, Explore Two
Rivers, and Main Street. Other boards still depend on minutes; an empty roster
is not evidence that a board has no members.

### Navigation: Topic Click-Through Behavior

Topic navigation follows these principles:

- **Topic cards are the primary discovery path.** The same card partial
  (`topics/_topic_card`) is used on the homepage, topics index, and
  meeting pages. Clicking any card goes to `/topics/:id`.
- **Topics browsing includes approved active and recurring topics with linked agenda items.**
  What Matters Now ranks topics with activity in the past 30 days by resident
  impact, then recency. The remaining list is ordered by most recent activity.
- **Meeting pages bridge to topics via the "Issues in This Meeting"
  section** placed after documents. Residents who read a meeting's AI
  analysis can discover deeper topic history through these cards.
- **Topic summary headers are not clickable.** AI-generated prose uses
  different language than canonical topic names, and the interaction
  wouldn't be apparent to residents unfamiliar with the topic concept.
- **Homepage meeting rows show topic pills filtered by importance.**
  Only approved topics with `resident_impact_score >= 2` appear as
  pills. No count cap, no overflow indicator. Empty cells are fine.
- **Agenda item topic tags** remain as inline links to topic pages
  (contextual, secondary navigation).

------------------------------------------------------------------------

## Site Access Model

Everything described above in Public Website Structure is what the site
shows when access is fully open. Whether an anonymous visitor actually
receives all of it depends on a site-wide access mode.

A `SiteSetting` singleton holds `access_mode`, switchable by an admin at
`/admin/site_settings` with no deploy:

- **`open`** — the site behaves exactly as described above. Everything is
  visible to anonymous visitors. **This is the default**, including on a
  fresh database, so shipping the access-mode feature changes nothing
  about a running deployment until an admin deliberately flips the
  switch.
- **`gated`** — anonymous visitors get a teaser tier on each public page:
  enough to know what the site covers, not enough to read the reporting
  itself. Signed-in members with an approved account always see
  everything, in both modes.

Routing never depends on the mode — no page redirects an anonymous
visitor between modes, and no page requires an account to be reached.
Only the amount rendered changes. Which sections stay visible and where
each page's teaser cuts off is specified per surface (Home, Meetings
index/show, Topics index/show, Committee show, Member show, Search) in
`docs/superpowers/specs/2026-07-24-tiered-public-access-design.md` —
that table is authoritative for surface-by-surface detail and is
intentionally not duplicated here.

Admin surfaces are unaffected by `access_mode` in both modes.

The saved mode applies on the next navigation. The public layout opts out
of Turbo page snapshots so Back and Forward request the current reporting,
navigation links, and access guidance from the server.

### The invariant

**Withheld content is never rendered to an unverified anonymous visitor.**
Not hidden with CSS, not blurred, not `aria-hidden`, and not smuggled into `data-` attributes,
`title=`/`alt=`, `<meta>` tags (including `og:`/`twitter:`), inline
JSON, turbo-stream payloads, or `?page=N` / format-variant responses of
the same URL. If an unverified anonymous visitor may not read something,
it must not appear in the response body, by any route. A helper that builds
share text, a meta description, or any other out-of-band content must
consult the gating predicate itself — gating the primary view template
is not sufficient. This is a hard architectural constraint, not a
preference: seven real leaks of exactly this shape were found and fixed
while building the feature. Several were helpers that built share text
or a meta description from content the page displayed at the time the
helper was written — a justification that expired silently when the page
changed.

Views and helpers gate withheld reporting on one predicate,
`gated_for_visitor?`, and two shared primitives, a `teaser` truncation
helper and a `shared/_gate` sign-in prompt partial. They never branch
on authentication state or `SiteSetting` directly.

Application invitations are separate from that gate. The public header,
the sign-in page, and the Account page use `site_gated?`, the existing
site-wide access-mode predicate. They do not use `gated_for_visitor?`,
because a signed-in Account page is never a gated visitor. Open mode
hides those invitations and the sign-in page says that reading is
public. Gated mode keeps the existing invitation wording. The
application URL stays reachable by a direct link.

### Verified crawler access

In gated mode, selected verified crawlers can read full reporting on public
HTML pages without a member account. A request whose `Accept` is `*/*` is
still that HTML page. This includes Googlebot, Google's
inspection tool, Bingbot, ChatGPT search/user retrieval, Claude search/user
retrieval, and Perplexity search/user retrieval. Supported identities and
official verification sources are documented in `docs/verified-crawler-access.md`. Both bot identity
and source IP must match. Missing or expired verification data keeps requests
gated. Forwarded addresses are accepted only through configured trusted proxy
hops, and reporting responses cannot enter a shared or browser cache.

The owner accepts indirect human access through authorized AI services.
Crawler permission does not authenticate a user or grant account/admin access.
Gated pages declare their registration requirement through paywall JSON-LD,
with no withheld reporting in the markup. Scheduled jobs refresh official IP
ranges; page requests make no verification network calls. Grok remains at the
anonymous tier until an operator verification source or an authenticated
publisher arrangement is confirmed; a claimed Grok identity is insufficient. Tracked in GitHub Issues: #141 (https://github.com/AndreRobitaille/TwoRiversReporter/issues/141).
For live retrieval checks, explicitly generated 48-hour diagnostic URLs expose
synthetic public/gated codes and record request identity and access decisions.
They contain no reporting and use the same crawler gate as public reporting.

Discovery follows the same audience boundary. Rails generates `/sitemap.xml`
from approved topics, canonical meetings, active/dormant committees, and civic
member pages for approved members, verified crawlers, or open mode. Anonymous
gated requests receive only the homepage and About links. Sitemaps never
contain reporting text and always disable caching. Topic and meeting `lastmod`
dates include related briefing/summary/record updates; composite member and
committee pages omit dates rather than use misleading parent timestamps.
Public `/llms.txt` provides a small site guide with stable navigation, source
and access guidance, and a sitemap link. HTML links to it with `describedby`.
It is discovery metadata and grants no access. `robots.txt` advertises the
sitemap and permits the supported reporting identities while excluding admin.
It does not disallow application paths. Its comment does not say that full
reporting always requires server-side verification. The access mode decides
who sees full reporting. Every application response sends
`X-Robots-Tag: noindex, follow`, including the new form, the submitted
confirmation, the emailed edit form, a validation-error re-render, and an
invalid or expired link, so a crawler can fetch the page and read that
instruction. Application URLs stay out of the sitemap.
Both public text files refresh after an hour with conditional revalidation;
the production asset cache lifetime does not apply to these stable URLs.

Search metadata reuses existing public content. Topic descriptions fall back
to the public topic dek and the existing title-case formatter; briefing
headlines remain available only to allowed audiences. Official profile titles
and descriptions use the current office first, then the first displayed
current voting membership (City Council first, otherwise alphabetical), with
the page's existing role label. Ended/staff/non-voting memberships cannot
supply a current title. These metadata rules do not change page headings,
navigation, topic identity, or access tiers.

The homepage declares the canonical site name in `WebSite` JSON-LD, and the
publisher's `Organization` links the owner-confirmed Two Rivers Matters Facebook
page with `sameAs`. Meeting pages omit incomplete `Event` data until reliable
venue information and its on-page presentation have been reviewed. Removing
invalid markup does not establish eligibility for Google's event features.

### Sign-in and access requests

Access mode changes what an anonymous visitor is shown; it never changes
who can hold an account or how they get one. Both are described in
Membership and Authentication below.

------------------------------------------------------------------------

## Membership and Authentication

**The site has no passwords.** No password, TOTP, recovery-code or other
MFA mechanism exists anywhere in the application, and the columns that
once held them have been dropped. There is nothing for a member to
remember, nothing to reuse from another site, and nothing to leak in a
database compromise.

An account is an email address. Two things can prove control of it:

- **A magic link** — a single-use, short-lived link mailed to the
  address. Only a digest of the token is stored, so the database never
  holds anything that could be replayed.
- **A passkey** — a WebAuthn credential bound to the site's domain,
  registered after a first sign-in. Phishing-resistant, and the normal
  path for anyone who signs in often.

### Membership is granted, not self-served

Anyone may apply. Nobody is admitted automatically. An applicant gives
an email address, receives a link back to a form, submits their name and
address and any note they want to add, and waits for an administrator to
approve or reject it. Approval activates the account and mails a sign-in
link; rejection records a reason.

This is deliberate. The audience is one small city, the reporting is
about identifiable neighbours, and open registration would make the
membership list a resource for anyone who wanted one. A human decision
per member is affordable at this scale and is the point.

Administrators are created only by other administrators, never through
the application flow, and the application is the only self-service
route into the system.

While the site is open, the public header, the sign-in page, and the
Account page do not invite a new application. The sign-in page says
that reading is public. Gated mode keeps those invitations and their
wording. Neither mode changes who can hold an account, how sign-in,
passkeys, settings, or API credentials work, or the access mode itself.
The application flow is not a general API registration and it does not
request administrative privileges.

### Constraints

These are architectural requirements, not implementation preferences.

- **Sign-in must not disclose who holds an account.** Every address
  submitted at sign-in gets the same response in the browser, whether it
  belongs to an active member, an application still under review, or
  nobody at all. The distinction is delivered by email, to the person
  who actually controls the address. In a small city, letting a visitor
  probe who holds an account would expose those residents to local
  retaliation. Any change that makes the three cases distinguishable —
  a different message, status, redirect or delay — breaks this.
- **A partial email configuration must not be reachable.** The
  non-disclosure property depends on every sign-in branch being able to
  send its message. A deployment missing any of them is refused at boot
  rather than allowed to serve, because a branch that fails is a branch
  that is distinguishable. See the `deploying` skill.
- **Emailed links must be absolute.** They are read in a mail client,
  where a bare path resolves against nothing. The magic link is the only
  way most members can sign in.
- **Sign-in is rate-limited per address and per source**, so the mail
  path cannot be used to flood an inbox or to enumerate by volume.
- **Administrative tools require a passkey**, over and above being an
  administrator. Email alone is not sufficient to reach anything that
  can change the site or its membership.
- **Sessions are long-lived but not permanent.** A session expires after
  60 days of inactivity, refreshed by use, and never lives past one year
  from creation regardless of how often it is used — a rolling limit and
  a hard ceiling, so an abandoned session does not stay valid forever and
  a continuously-used one does not stay valid indefinitely either.
  Members are not asked to sign in repeatedly under ordinary use.
  Administrators can revoke any session, or all of a user's sessions, at
  any time.
- **A session that resurfaces somewhere unfamiliar is not trusted with
  everything it was trusted with before.** The site notices when a
  cookie is being used from a different network or a different browser
  than it was last seen in, and asks for a fresh proof of identity —
  a step-up — before allowing the highest-risk actions: deleting a
  member or their application, granting or creating admin access, or
  changing a member's passkeys. A mismatch never signs anyone out or
  blocks ordinary browsing; it only withholds those specific actions
  until the step-up succeeds. The cost of this is accepted deliberately:
  an administrator working from a genuinely new network or device pays
  for it with one extra proof of identity.
- **All transactional mail goes through one path.** There is a single
  outbound email seam and a single provider. Nothing else in the
  application sends mail.

Data model, flow-by-flow behaviour and error handling are specified in
`docs/superpowers/specs/2026-07-23-passwordless-auth-and-applications-design.md`;
the visual treatment is in
`docs/superpowers/specs/2026-07-24-passwordless-auth-visual-design.md`;
session lifetime, step-up reauthentication and the network/device
matching behind it are specified in
`docs/superpowers/specs/2026-07-25-session-and-reauthentication-hardening-design.md`.
Production configuration and its failure modes are in the `deploying`
skill. None of that is duplicated here.

------------------------------------------------------------------------

## Quality Bar

The system must:

- Never fabricate decisions or votes
- Link to official documents for allowed readers; gated anonymous meeting pages
  retain disabled source labels with no source URLs, per the owner-approved
  July 24 public-access specification (October 11 clarification, #172).
- Remain usable if AI fails
- Be transparent about extraction quality
- Preserve long-term civic memory

------------------------------------------------------------------------

## Production Deployment

The site is live at `https://tworiversmatters.com`, deployed via Kamal 2
to a Hetzner VPS. See `CLAUDE.md` for full infrastructure details.

### Current Status (as of 2026-04-08)

The following status and suggested schedule are historical. Current repository
configuration declares `Scrapers::DiscoverMeetingsJob` daily at 11pm in
`config/recurring.yml`; this establishes configured intent, not proof of live
worker execution. Verify runtime separately when production inspection is
authorized. The overnight workflow audit makes no production scheduling changes.

The production server runs the full application: public-facing pages,
admin interface, and Solid Queue job processing (in-process via Puma).
The production database was seeded from the development database and
contains all meetings, topics, members, and summaries.

### Operational Priorities

GitHub issues now affect the live production server. Priority areas:

1. **Scraper reliability** — `Scrapers::DiscoverMeetingsJob` must run
   on a recurring schedule to keep the site current. This is the
   primary driver of all downstream data: document downloads, text
   extraction, topic detection, and summarization. Not yet scheduled
   in `config/recurring.yml`.

2. **Full pipeline automation** — The ingestion pipeline
   (discover → parse → download → extract → topics → summarize)
   should run end-to-end without manual intervention. Each job
   enqueues the next, but the entry point (discovery) needs a cron
   trigger.

3. **Monitoring** — Job failures on production should be visible.
   The admin dashboard at `/admin/job_runs` shows job history. Tracked in GitHub Issues: #61 (https://github.com/AndreRobitaille/TwoRiversReporter/issues/61).

4. **Data safety** — Production database backups are still not
   automated. The Postgres data lives in a Docker volume
   (`two_rivers_reporter_pgdata`). A `pg_dump` cron should be
   set up. Backups taken so far have been manual; the command and
   the location of the existing dumps are in the `deploying` skill.
   A destructive migration (dropping the password, TOTP and
   recovery-code columns) has already shipped against this. Tracked in GitHub Issues: #140 (https://github.com/AndreRobitaille/TwoRiversReporter/issues/140).

### Jobs That Need Recurring Schedules

| Job | Suggested Schedule | Why |
|-----|--------------------|-----|
| `Scrapers::DiscoverMeetingsJob` | Every 6 hours | Discover new meetings from city website |
| Database backup (`pg_dump`) | Daily at 2am | Disaster recovery<br>Tracked in GitHub Issues: #140 (https://github.com/AndreRobitaille/TwoRiversReporter/issues/140). |

------------------------------------------------------------------------

## Instructions for AI Coding Tools

- Treat this document as authoritative.
- **Before any work, also read these two documents:**
    - **`docs/AUDIENCE.md`** — Who uses this site, how they behave,
      and what they care about. All UI, content, and prioritization
      decisions must account for this audience.
    - **`docs/topics/TOPIC_GOVERNANCE.md`** — Binding rules for all
      topic extraction, classification, summarization, and lifecycle
      logic.
- Treat `docs/topics/TOPIC_GOVERNANCE.md` as binding for all Topic
    logic.
- Meetings are inputs. Topics are the organizing layer.
- Do not introduce new services or frameworks.
- Prefer clarity over abstraction.
- Ask before changing data models.
- Never commit secrets.
- For topic cleanup automation and triage runs, see `docs/topic-triage-tool.md`.
