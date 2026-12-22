# Data dependencies and background behavior

These transitions change user-visible state without another form submission.
They need the same start/action/result/observation/follow-up reasoning as browser
workflows. This baseline inspected source/configuration; no jobs were executed,
sources fetched, or production schedules verified.

## Dependencies and record meaning

| Records | User-visible meaning and authority | Depends on / consumers |
| --- | --- | --- |
| `User`, `MembershipApplication` | Website membership and private submitted profile/review state | Email/application tokens; own Profile and admin User Accounts |
| `Session`, `MagicLink`, `PasskeyCredential`, `KnownContext`, `SignInAttempt` | Authentication, proof freshness, remembered context, bounded link delivery | Browser cookie/challenge, server eligibility, provider email; AUTH-01–12 |
| `ApiAccessToken`, `AuditEvent` | Fixed-scope API authority and sensitive-action snapshots | Eligible owner, HMAC secret, expiry/revocation; AUTH-13–15/ADM-20 |
| `SiteSetting`, `Current` | Open/gated mode and per-request identity/access memoization | Setting defaults to open if absent; not an account-approval setting |
| `Committee`, `CommitteeAlias` | Current governing-body identity and context; meeting retains historical body name | Discovery resolution; public directory, AI prompt context |
| `Member`, `MemberAlias`, `MemberPosition`, `CommitteeMembership` | Civic people, name resolution, current public offices/board rosters | Canonical/manual/seeded/attendance authority precedence; RES-09/10 |
| `Meeting`, `MeetingDocument` | Event identity, cancellation, associated committee, archived originals/recording and extraction quality | City page/HTML/PDF/captions; RES-05–08/API; scheduled does not mean proved held |
| `Extraction`, `AgendaItem`, `AgendaItemDocument` | Text/page evidence, substantive agenda anchors and documents | Download/PDF extraction/OCR/agenda parse; topic and motion matching |
| `Motion`, `Vote`, `MeetingAttendance` | Current meeting's official motion/vote and roll-call record | Minutes extraction and identity resolution; not inferred official outcomes from transcript |
| `Topic`, `TopicAlias`, `TopicBlocklist`, `AgendaItemTopic`, `TopicAppearance`, `TopicStatusEvent`, `TopicReviewEvent` | Persistent concern, canonical lookup, review/reuse/lifecycle state and event continuity | Substantive evidence, extraction/triage/continuity and human corrections |
| `MeetingSummary`, `TopicSummary`, `TopicBriefing` | Generated resident analysis, per-meeting topic context and rolling history | Source catalog, complete source text, retained agenda IDs, allowed knowledge context |
| `KnowledgeSource`, `KnowledgeChunk`, `KnowledgeSourceTopic` | Background retrieval context with origin/status/verification | Note/PDF ingestion, embeddings, extracted/pattern material; remains separate from official artifacts |
| `Entity`, `EntityFact`, `EntityMention`, `StanceObservation` | Internal knowledge/evidence structure | Internal extraction/retrieval; no standalone resident CRUD interface mapped |
| `PromptTemplate`, `PromptVersion`, `PromptRun` | Saved prompt contract/version and retained model input/output | All AI via `Ai::OpenAiService`; admin prompt editor/examples; excluded from resident API |
| `GeneratedImage`, Active Storage attachments | Illustrative asset with source/override/status/fingerprint | Uploaded/generated file; public display only when selected/ready; not evidence |
| `TranscriptImport`, Solid Queue executions/processes | Workflow progress/errors versus job scheduling/completion/worker heartbeat | Admin workflow and workers; these are separate stores of success/failure evidence |
| `Redirect` | Maintained historical topic/URL navigation, hit counter and cache | Topic merge or admin change; middleware GET/HEAD before route dispatch |

Sources: [models](../../app/models/application_record.rb),
[architecture handbook](../../CLAUDE.md), [development plan](../DEVELOPMENT_PLAN.md),
and workflow-specific links below. There is no public commenting, self-approval,
profile editing, event registration, or notification-center workflow in this
route/interface inventory. Do not infer those capabilities from generic models.

## Reporting flow

```mermaid
flowchart TD
  city[City meeting pages and official documents] --> discover[Discover one canonical event]
  discover --> download[Download and archive evidence]
  download --> text[Extract text and pages or OCR]
  text --> agenda[Parse substantive agenda anchors]
  agenda --> topics[Resolve topics and preserve appearances]
  text --> official[Minutes based votes and attendance]
  recording[Recording captions or uploaded SRT] --> transcript[Stored supplemental transcript]
  text --> recap[Source catalog and meeting analysis]
  transcript --> recap
  topics --> recap
  knowledge[Approved knowledge context] --> recap
  recap --> continuity[Per meeting topic summaries and rolling briefings]
  official --> pages[Resident HTML and read only API]
  continuity --> pages
  recap --> pages
  pages --> access[Audience and format appropriate projection]
```

This is a conceptual dependency map, not a promise of synchronous execution.
Jobs can be queued/delayed, skipped, retried, or fail between these boundaries.

## BG-01 — Discover/update an event and preserve cancellation (P1)

The [December 19 discovery check](meeting-records-and-search-2026-12-19.md)
distinguishes a failed listing parse from unchanged rows, a calendar empty
state and a normal date cutoff. Only the failure needs operator attention.

- [Revised city notices](meeting-notices-2026-12-15.md) can move the same
  event within its Central day. A reviewed superseded notice retains its
  original event data. Discovery and the repair sweep skip that notice.
- **Start / data:** city listings, exact committee/start identity, alternate
  detail URLs/titles and cancellation; existing records/documents.
- **Trigger:** scheduled discovery or explicitly launched full pipeline refresh.
- **Required state / visible outcome:** identify new/changed events and enqueue
  needed processing; maintain one public canonical event without losing source
  records. A stale listing does not undo cancellation (RES-08).
- **Next:** newly linked documents advance enrichment; unchanged discovery does
  not misrepresent a new source publication or content update. The scheduled job
  also queues BG-08 campaign recovery before fetching the city listing, using
  the existing nightly schedule.
- **Failure variants:** unreachable/changed HTML, unresolved body, duplicate race,
  malformed time, parse failure after discovery, missing worker.
- **Observed:** [DiscoverMeetingsJob](../../app/jobs/scrapers/discover_meetings_job.rb),
  [ParseMeetingPageJob](../../app/jobs/scrapers/parse_meeting_page_job.rb),
  [FullPipelineRefreshJob](../../app/jobs/scrapers/full_pipeline_refresh_job.rb),
  [Meeting](../../app/models/meeting.rb).
  The full-refresh test supplies the detail page through a transport fixture.
  It checks that discovery skips parse enqueueing, the inline parser records a
  successful parse, and the repair sweep leaves the parse queue empty.
  A `/bc-coa/` listing titled "Committee On Agenda" is stored as Committee on Aging
  ([CommitteeOnAgendaName](../../app/services/scrapers/committee_on_agenda_name.rb))
  and reuses a meeting under the bad title only when its stored source is also
  `/bc-coa/`. The data migration renames only meetings on that path, with
  `update_columns`, and does not enqueue summarization or topic jobs. Renaming
  the committee row in place uses the same leftover-reference rule as the merge:
  it happens only when no meeting or topic appearance would still point at that
  committee after the corrected meetings move. Other references stay on the old
  row. A redirect written by that migration deletes the `redirects/lookup_map`
  cache entry after the outer transaction commits, matching `Redirect`'s callback.
  A concurrent lookup before commit cannot leave the old map cached afterward;
  a rollback leaves the map intact. Identical active membership
  duplicates can be consolidated, but conflicting roles or provenance abort the
  transactional migration for explicit review. See the
  [October 30 correction evidence](committee-on-aging-2026-10-30.md).
- **Reviewed scheduling contract:** recurring.yml currently declares discovery
  daily at 11pm. The older unscheduled/six-hour suggestion is historical.
  Configuration and a passing local enqueue test do not prove production
  execution or the city's publication time; see [behavior contracts](behavior-contracts.md).
- **Agenda preview recovery:** the scheduled discovery job checks upcoming and
  recently held meetings for a preview withdrawn after a topic-context change.
  The withdrawal also dispatches recovery after commit. The targeted check
  requires the same current official agenda PDF and yields to a newer source
  tier. It uses the current topic briefing and omits the recovery run's topic
  and image jobs. Durable audit receipts enforce two attempts per withdrawal,
  at least twelve hours between attempts, and ten starts per day. Reruns
  after publication make no paid calls. See
  [AgendaPreviewRecovery](../../app/services/meetings/agenda_preview_recovery.rb)
  and the [nightly and HTTP checks](../../test/integration/agenda_briefing_context_test.rb).
  On December 1 at `4cf3fef1` plus the recovery changes, 165 targeted Rails
  tests and both meeting-withdrawal browser journeys passed with deterministic
  providers. Removing the scheduling hook in an isolated copy failed the
  nightly enqueue assertion, which passed again after restoration. Read-only
  local requests using the synced records found both affected meetings eligible,
  with six and fifteen official items rendered respectively.
- **Council budget boundary:** the admin full-refresh sweep may requeue
  budget-paused minutes work. Admission supplies no new budget, attempt or
  provider call when limits still hold. Source collection and deterministic
  publication remain independent. See [budget checks](council-spend-reservations-2026-11-07.md).

## BG-02 — Enrich agenda/packet content, then supersede with minutes (P0)

A [mixed packet check](meeting-records-and-search-2026-12-19.md)
covers sparse pages with scans inside a readable PDF. Keep the physical
page numbers and the original text. Attribute conflicting accounts to the
staff memo, application and estimate and use the minutes for the outcome.

If a historical agenda becomes readable after the minutes-based roll call was
published, an administrator can review the new agenda against its retained PDF.
The prior vote extraction must have had an empty agenda. The receipt pins that
extraction, the recovered agenda items and the agenda document version. Replaying
the facts stage preserves the publication and vote IDs. An edited heading or a
replacement PDF requires another review. An operator repairing a specific later
meeting can request the same review for a held meeting in the existing archive.
The one-time historical ceiling includes the approved $1 completion supplement.
The spending integration test exercises admission at the revised $76 total.
The historical batch integration tests exercise both paths with simulated provider
transport, including replay and the refusal of canceled or future later meetings.

- **Start / data:** archived agenda/packet with multiple substantive items;
  later minutes containing distinct closing action and official votes/attendance;
  separately scanned/empty PDF and same SHA/HTTP 304 refetch.
- **Trigger:** document arrival/download→text/page extraction/OCR→agenda/topic work→recap.
- **Required state / visible outcome:** original artifact/quality retained;
  agenda evidence/associations survive minutes re-extraction; preferred recap is
  minutes > transcript > packet > agenda preview. Source/timing banners remain
  honest, and the site can expose schedule/sources when AI fails.
- **Next:** verify source characters/pages and distinctive events → parsed agenda
  IDs → topic appearances → recap item details/highlights → topic context/briefing →
  HTML/API. Compare counts AND distinct identities/content at each major boundary.
- **Minutes attribution correction:** the existing validator accepts explicit
  passive motion wording and roster-unique initials. Verified roles survive
  meeting publication and shared topic inputs; accepted votes are unchanged.
  See [source and workflow checks](minutes-motion-attribution-2026-11-08.md).
- **Failure variants:** download failure, OCR poor/no text, missing prompt,
  unsupported motion excerpt/tally, context overflow, stale lower-tier recap,
  partial enqueue races. Delay is not completion evidence.
- **Observed:** [DownloadJob](../../app/jobs/documents/download_job.rb),
  [AnalyzePdfJob](../../app/jobs/documents/analyze_pdf_job.rb),
  [OcrJob](../../app/jobs/documents/ocr_job.rb),
  [ParseAgendaJob](../../app/jobs/scrapers/parse_agenda_job.rb),
  [ExtractVotesJob](../../app/jobs/extract_votes_job.rb),
  [SummarizeMeetingJob](../../app/jobs/summarize_meeting_job.rb).
  Source branches queue packet recap immediately, agenda preview after 5 minutes,
  and minutes recap after 10 minutes. None was run for the map.

- **November 7 artifact foundation:** full-byte downloads retain immutable
  `MeetingDocumentVersion` records and archived blobs, atomically with replacement.
  Same-source identical bytes reuse a version without queuing analysis; delayed
  responses are rejected after another fetch/source edit. Ordinary document
  deletion unlinks retained versions instead of deleting their evidence.
  Legacy HTTP 304 does not create a version without bytes. This changes the
  download boundary only; vote/attendance extraction still lacks coordinated
  source-version publication. See [scope and verification](council-evidence-2026-11-07.md).
- **November 7 extraction foundation:** PDF/OCR results retain immutable full-text
  and raw/cleaned page versions linked to the downloaded artifact. The source
  identity and attachment are pinned before commands execute; stale or incomplete
  output cannot replace pages/text. Blank pages remain numbered, and OCR image
  count must match `pdfinfo`. Current successful extraction retries do not queue
  downstream analysis; completed OCR takes precedence over PDF retries. This
  does not yet version vote/attendance rows or move resident readers to archived
  evidence. See [boundary and fault evidence](council-text-versions-2026-11-07.md).
- **November 7 fact publication:** vote/attendance jobs retain separate
  `MinutesExtraction` outputs and publish a source-matched pair through
  `MinutesPublication`. Completed stages are independently inspectable; a missing
  counterpart leaves the prior display pair intact. Claims and stage keys avoid
  duplicate calls, while deterministic context changes reuse extraction. The
  existing nightly sweep recovers missing/changed work, respecting stage attempt
  limits and uncertain outcomes. Oversized inputs are held before provider
  transport. See [parallel, HTTP and fault evidence](council-fact-publication-2026-11-07.md).
  Decision identities are covered by the later slice below; explicit corrections
  and #238's dollar ledger remain open.
- **November 7 minutes request accounting:** the actual vote/attendance transport
  now receives a 4,000 completion-token limit and a durable per-attempt receipt
  committed before dispatch. Usage, response model/ID, finish reason and partial
  output remain inspectable independently of PromptRun pruning. Non-stop responses
  are held without automatic retry or fact publication; unknown outcomes retain
  their receipt. See [request boundaries and fault evidence](minutes-request-receipts-2026-11-07.md).
  The following slice adds reservations against approved estimates; real
  token/pricing validation and paid-pilot authorization remain open.
- **November 7 council minutes reservations:** selected meetings retain a budget
  requirement across ordinary deliveries and source changes. An internal job
  binds pending work to an explicitly authorized run/day and exact prepared
  request estimates. Selection and claims serialize on the meeting lock so an
  ordinary worker cannot claim from an earlier unbudgeted snapshot.
  Admission now locks month then day then run, enforces request/run/day/month,
  request-count, concurrency and declared-token limits, and commits the full
  integer micro-USD reservation with the receipt before transport. Completed
  responses release only concurrency; unknown outcomes retain amount and slot.
  Budget pauses preserve attempts; completed facts and deterministic correction
  still reuse without calls. No other AI paths or new schedule are enrolled.
  Token counts/rates are supplied approved preflight inputs, not automatically
  verified prices or measured tokenization. See [real database contention and
  fault evidence](council-spend-reservations-2026-11-07.md) and the subsequent
  [monthly cap and cost report](council-monthly-costs-2026-11-08.md).
- **November 7 passage locations:** new vote stages check model-supplied excerpts
  against retained pages with code. Unique passages retain exact character ranges
  and page hashes, including across page breaks; unavailable/ambiguous evidence
  stays unresolved. A location match is not approval of a vote or interpretation.
  Old stages are not automatically re-extracted. See [source revision and fault
  evidence](council-evidence-locations-2026-11-07.md).
- **November 7 decision identity:** publication now records immutable observations
  and stable opaque decision IDs, using exact excerpt/sequence/agenda context
  correspondence and independent retained-passage ordering. The first supported
  evidence can establish a baseline without assigning older unresolved records.
  Unresolved changes retain candidates and withdraw the old
  current identity reference; unrelated matches continue. No semantic approval
  is inferred. See [replay, revision and concurrency evidence](council-decision-identities-2026-11-07.md).
  Identity correction persistence follows below. Topic motion-evidence references
  follow in BG-04; broader lifecycle dependencies remain open.
- **November 7 identity corrections:** an internal service records append-only
  identity reviews and changes the effective assignment without overwriting raw
  extraction. Identical requests replay once; stale reviews fail. Same-source,
  unchanged observations retain applicable review; changed/conflicting evidence
  retains the review references while withdrawing its current identity link.
  Lost correspondence and an intervening empty publication retain possible review
  dependencies; unchanged unrelated decisions can still advance.
  See [correction, retention and concurrency
  evidence](council-identity-corrections-2026-11-07.md). Operator UI, factual-value
  corrections and dependent narrative withdrawal remain follow-on work.

## BG-03 — Add recording context without replacing official evidence (P0)

- **Start / data:** council recording/captions or uploaded SRT, substantive packet/
  agenda and optional current minutes; long transcript with distinct final action.
- **Trigger:** discovered transcript, direct transcript task, or ADM-14 workflow.
- **Required state / visible outcome:** store raw SRT and plain text with recording
  provenance; captions support preliminary attributed reporting. Available official
  proposal evidence remains supplied; minutes retain authority when present.
  Full input is retained or analysis fails instead of silently truncating.
- **Next:** compare input and final action through meeting analysis→topic summary→
  rolling briefing→display. Published recording remarks are paraphrases. Transcript
  observations do not create official `Motion`/`Vote` records.
- **Failure variants:** blocked/no captions, wrong date/video/meeting, invalid SRT,
  reused/replaced transcript, provider failure, lost packet PDF or closing text.
- **Observed:** [DiscoverTranscriptsJob](../../app/jobs/scrapers/discover_transcripts_job.rb),
  [TranscriptDownloader](../../app/services/documents/transcript_downloader.rb),
  [UploadedTranscriptImporter](../../app/services/documents/uploaded_transcript_importer.rb),
  [workflow job](../../app/jobs/admin/transcript_import_workflow_job.rb),
  [meeting summarizer](../../app/jobs/summarize_meeting_job.rb).
  Identical uploaded SRT content/URL/provenance now reuses its document and
  dependent briefing receipt. Replacement and withdrawal share a transaction;
  [source-withdrawal checks](council-source-withdrawal-2026-11-07.md) cover concurrent
  first publication and failed replacement. General meeting-stage paid-call
  idempotence remains separate.

## BG-04 — Update topic continuity and resident priorities (P1)

- [Cancellation withdrawal](../../app/services/topics/withdraw_cancelled_briefings.rb)
  removes dependent briefings from publication under the topic locks.
  Delayed briefing jobs recheck the meeting and current inputs before saving.
  A [new admin rerun](meeting-notices-2026-12-15.md#december-18-briefing-reruns)
  can use an earlier eligible meeting without reviving the withdrawn prediction.
- **Start / data:** exact/alias/novel concern, multiple agenda appearances and
  bodies, historical/future evidence, protected human overrides and blocklists.
- **Trigger:** topic extraction/reanalysis, triage, continuity, briefing/description
  refresh; ADM-06/07/08 correction followed by downstream work.
- **Required state / visible outcome:** specific persistent concern retains civic
  memory; uncertainty/scope/major identity changes remain reviewable. No routine
  procedural category substitutes for a topic. Missing analysis is not evidence
  to erase substantive appearances. Law-rewrite versus individual-appeal priority
  follows the explicit Governance contract, not a low-salience model label.
- **Next:** public identity/impact/headline/timeline and API updated discovery
  reflect supported changes; manual description/impact overrides are preserved;
  disappearance alone is not resolution.
- **Failure variants:** collapsed distinct events, wrong agenda ID/body/date,
  alias normalizer collision, blocked canonical name reuse, future knowledge
  leaking into past per-meeting context, lost preliminary provenance.
- **Observed:** [ExtractTopicsJob](../../app/jobs/extract_topics_job.rb),
  [MeetingReanalysisService](../../app/services/topics/meeting_reanalysis_service.rb),
  [ItemDetailsMatcher](../../app/services/topics/item_details_matcher.rb),
  [SummaryContextBuilder](../../app/services/topics/summary_context_builder.rb),
  [briefing job](../../app/jobs/topics/generate_topic_briefing_job.rb),
  [description job](../../app/jobs/topics/generate_description_job.rb),
  [Topic Governance](../topics/TOPIC_GOVERNANCE.md).

November 7 motion-evidence update: continuity events pin retained decision
observations, keep distinct same-day decisions and reuse events on reprojection.
Current summary/briefing inputs exclude superseded, orphaned and unlinked motion
events, while historical records remain inspectable. Topic merges retain both
histories and expose each current motion once. See [source-to-context, concurrency
and fault evidence](council-topic-evidence-2026-11-07.md). This does not withdraw
already generated narratives or validate extracted factual interpretations.

November 7 generation dependency update: shared topic-summary and full-briefing
stages retain dependency receipts, reuse identical completed inputs and reject
changed inputs or delayed output before publication. Future briefing/description
inputs omit known-stale prior analyses; topic context omits known-stale meeting
item details. Both ordinary meeting processing (BG-02) and operator reanalysis
use the same topic-summary guard. See [behavior, cost limits and fault evidence](council-topic-generation-2026-11-07.md).
Known decision-identity corrections now withdraw dependent stored briefings and
illustrations in the review transaction; resident reads omit them until checked
full generation replaces them. See the bounded [withdrawal contract and QA](council-briefing-withdrawal-2026-11-07.md).
Ordinary document save/destroy/touch transactions now also withdraw known catalog
and motion-dependent briefings; see [source-change QA and its limits](council-source-withdrawal-2026-11-07.md).
Knowledge changes and other generated projections remain separate work.
Other stored resident prose and all-writer atomic invalidation remain separate.

Agenda previews now consume only published briefing context and recheck consumed
identities, content and eligibility under topic locks before saving a provider
response. See [agenda-preview transition and concurrency checks](agenda-briefing-context-2026-11-07.md).
Saved meeting summaries now withdraw on changes to recorded document dependencies;
see [summary publication, consumers and QA](meeting-summary-withdrawal-2026-11-07.md).
Saved summaries also retain their consumed structured motion context. Fact
republication withdraws incompatible known summaries and illustrations atomically;
compatible context survives. Final summary publication and consumers recheck the
receipt. See [summary fact dependencies and verification](meeting-summary-facts-2026-11-07.md).
Saved previews now retain consumed topic-briefing sections. Normal briefing,
topic and alias changes withdraw invalid known dependents; checked consumers use
topic-before-summary locks, and API freshness includes withdrawal. See
[saved agenda dependencies and concurrency evidence](agenda-summary-dependencies-2026-11-07.md).
Newly extracted knowledge now retains its supporting summary identity and payload
receipt. Summary changes/removal withdraw known dependents without erasing text,
review state or chunks. Fresh retrieval, topic input receipts and pattern inputs
omit withdrawn evidence; checked triage and ingestion reject late work. See
[knowledge dependencies, browser behavior and fault evidence](knowledge-summary-dependencies-2026-11-07.md).
Additional raw-document inputs now retain their own catalogs and text-version
identities; document changes/removal withdraw their known knowledge dependents.
See [raw-source dependency checks](knowledge-source-dependencies-2026-11-07.md).
Other retrieval/participant inputs, stored patterns and generated
knowledge-dependent projections remain separate work.

December 22 knowledge update for BG-02, BG-03 and BG-04. Verified manual notes
linked to a meeting reach its recap directly and, with verified topic links,
reach that meeting's digests and the rolling briefings. Each stays separate
from evidence of a recorded vote. Topic retrieval now allows ten items and
7,500 body characters. Knowledge extraction uses both discussion and minutes
when available, retains receipts for the documents used and excludes the
recap headline. It checks for exact repeated text locally. Inactive accounts
stay out of retrieval and pattern inputs. The standard prompt refresh
preserves the extraction, pattern and review contracts.
See [rerun and retrieval checks](knowledge-reruns-2026-12-22.md).

Fact publication now withdraws stored briefings with invalid motion receipts even
when the source document is unchanged. Fact projection, automated audit and image
invalidation share one transaction; valid motion context survives a compatible
attendance refresh. See [fact-publication withdrawal evidence and limits](council-fact-withdrawal-2026-11-07.md).

October 24 leadership-context update: extraction carries administrator notes
from approved topics' existing appearances into the matching agenda item, so
reanalysis can rebuild links after removing the current join rows. The notes
are explicitly background, not meeting records; they do not force a tag or
cross into another item or meeting. `SummaryContextBuilder` separates
`admin_observation` notes into internal background without the contributor's
identity; community and social-media reports keep their resident-report label.
Briefing prompts integrate dated background without presenting its contributor
as a public source, preserve actual speaker/document attribution and uncertainty,
and supersede an older leave status when later evidence changes it. The existing
story field permits multiple short paragraphs when an approved manual note
explicitly requests a connected account; other topics retain the concise default.
All five background notes fit the October five-chunk, 6,000-character retrieval
limits. A signed opinion column is distinguished from independent reporting.
Explicit publication limits apply to both meeting summaries and the rolling
briefing; private verification notes do not enter retrieved knowledge context.
Story analysis may assess retaliation or self-interest when concrete evidence
supports that inference, with material counterevidence considered. Timing alone
and standing character judgments are insufficient. Neutral evidence-bearing
fields retain their existing contract; rendering must preserve the assessment's
basis and uncertainty.
The briefing constructs its full factual timeline before its editorial story.
The three-meeting limit on recent raw documents does not limit earlier events
retained in prior meeting analyses.
Validation is recorded in the
[topic-context validation](../testing/2026-10-24-topic-context-validation.md).

October 24 job-recovery follow-up: reference-only agenda title revisions retain
item IDs and downstream links; substantive or conflicting references remain
ambiguous. Automatic global triage is serialized, validates a strict response
schema before applying decisions, permits one fresh response after malformed
output, and skips identical completed input for one hour. Image failures retain
provider diagnostics; permanent HTTP rejections bypass transient retries. See
[behavioral and fault evidence](../testing/2026-10-24-background-job-recovery.md).

A full briefing save drops a vote tally when the two counts exceed the seated
cap of the one body named in that sentence. City Council's cap is 9 and the
Two Rivers School Board's is 7, the same counts the canonical roster parsers
require. Another body uses its current official or organization roster,
including a manual member on that roster. AI-extracted membership is not a
cap. A sentence that names more than one body keeps the tally. With no named
body, the tally is dropped only when every body on the topic has a cap and
the count exceeds the largest one. A measured range, such as a setback in
feet, stays. The check covers the headline, the upcoming headline, the story,
what to watch, process concerns, the factual record, and the rendered
editorial and record text. A date, a page range, a ratio, or a number outside
vote wording stays. An unchanged evidence receipt still reuses the stored
briefing, so this does not rewrite a briefing that was already published.

## BG-05 — Reconcile current rosters without rewriting attendance (P1)

- **Start / data:** canonical council/manager/organization roster, manual override,
  seeded memberships, recent minutes roll call and uncovered body.
- **Trigger:** explicit `rosters:sync` / reviewed `rosters:repair`; attendance extraction/reconciliation.
- **Required state / visible outcome:** manual > official city > organization >
  seeded > AI-derived fallback. Partial/malformed canonical source fails before
  ending valid memberships. Meeting attendance describes that meeting, not current office.
- **Next:** RES-09/10 and API show correct current title/role/provenance while
  historical attendance survives; uncovered board may have incomplete roster.
- **Failure variants:** source count/sections changed, duplicate names, guests
  misclassified, competing manual/source authority, stale office, withdrawn roster.
- **Observed:** [source registry](../../app/services/canonical_rosters/registry.rb),
  [Synchronizer](../../app/services/canonical_rosters/synchronizer.rb),
  [MembershipReconciler](../../app/services/committees/membership_reconciler.rb),
  [extraction job](../../app/jobs/extract_committee_members_job.rb),
  [roster tasks](../../lib/tasks/rosters.rake). No recurring roster sync is listed in this baseline config.

- **Local ties preview (November 28, 2026).** The reviewed
  [import](../../lib/tasks/civic_relationships.rake) records relationships
  against existing people. The profile reads
  [saved minutes](../../app/services/minutes/voting_record.rb) and sourced
  service dates on each profile request. The city discovery schedule runs
  at 11 p.m. Central. A reviewed committee service end and a complete Council
  reorganizational roll call can update the role independently of the family
  tie. An editor manages the tie in ADM-24.
  `bin/rails civic_relationships:refresh` previews the School Board's official
  roster while the body lacks saved voting minutes.
  `APPLY=1` persists an accepted snapshot. The local preview applied seven
  School Board seats and a fresh dry run reported zero changes. An incomplete
  roster leaves existing service in place. The annual job runs May 15 at
  9 a.m. Central and checks the district's May minutes or agenda when saved
  May voting minutes are unavailable. It accepts only a full seven-member roll
  call and records its source. The May 11, 2026 adopted minutes supplied seven
  commissioners, including one excused member. The local import updated the
  evidence links and a fresh preview reported zero changes. The Aging
  Committee's webpage was stale against its minutes and was excluded from the
  refresh. The [release guide](../DEPLOYMENT.md#local-ties-first-release)
  records the initial import and installation checks.

## BG-06 — Deliver notifications and retire expired auth evidence (P1)

- **Start / data:** newly submitted applications, last notification time,
  failed delivery, expired/used links and old contexts/sessions/throttle records.
- **Trigger:** submission notification job, synchronous sign-in/decision mail,
  daily expired-auth cleanup.
- **Required state / visible outcome:** owner receives intended usable email;
  admin batches are bounded and submitted applications are eventually surfaced;
  cleanup retires expired data without revoking valid authority/erasing audit.
- **Next:** AUTH-02/08 proves delivered-link use, not merely service return;
  known-context retention/cap reflect policy. PR #180 verifies a deferred batch
  due at prior delivery + one hour + one second, bounded retry and conditional
  claim rollback. Expired-link recovery ends when cleanup removes its record
  (owner decision October 11, #173); no retention extension.
- **Failure variants:** missing production template/config, provider timeout,
  cooldown drops pending notification, invalid absolute link, cleanup deletes active record.
- **Observed:** [TransactionalEmail](../../app/services/transactional_email.rb),
  [LoopsDelivery](../../app/services/loops_delivery.rb),
  [notification job](../../app/jobs/admin_application_notification_job.rb),
  [cleanup](../../app/jobs/expired_auth_records_cleanup_job.rb),
  [KnownContext](../../app/models/known_context.rb).

## BG-07 — Refresh crawler verification and expire diagnostics (P1)

- **Start / data:** cached official IP-range feeds, valid/invalid/expired ranges,
  configured trusted proxy chain and explicitly created 48-hour synthetic probes.
- **Trigger:** recurring feed refresh; later crawl/probe request and expiry.
- **Required state / visible outcome:** current exact identity+range can read only
  authorized reporting/discovery representations; invalid/missing/expired data
  falls back to anonymous gating. Page request does not fetch verification feeds.
- **Next:** feed failure is not an open access grant; expired diagnostic URL gives
  404 and synthetic content cannot enter sitemap/reporting. Crawler visits do not
  prove search indexing or publisher-tool submission.
- **Failure variants:** changed feed format, stale ranges, identity spoof, forwarded
  IP spoof, non-HTML format, expired probe still revealing content.
- **Observed:** [RefreshIpRangesJob](../../app/jobs/crawlers/refresh_ip_ranges_job.rb),
  [IpRanges](../../app/services/crawlers/ip_ranges.rb),
  [Verifier](../../app/services/crawlers/verifier.rb),
  [Probe](../../app/services/crawlers/probe.rb), [crawler policy](../verified-crawler-access.md).

## BG-08 — Extract a shared campaign source within a spending allowance (P1)

- The forum watcher queues caption preparation for matched City recordings. An editor verifies speaker labels before a forum enters campaign intake. [Forum discovery and replay](election-backfill-2026-11-27.md#queued-forum-discovery)
- The [HTR discovery job](../../app/jobs/discover_htr_questionnaires_job.rb) feeds the same source intake from the seasonal schedule or an admin backfill request. A saved article follows the existing extraction authorization. A link awaiting an editor’s copy stays in Elections. [Queue and reader verification](election-backfill-2026-11-27.md#queued-htr-discovery)
- The [Tuesday discovery follow-up](../../app/jobs/council_profiles/refresh_term_summaries_job.rb) waits for incoming evidence jobs, then checks sitting Council members with a verified term and tracked campaign positions. The [minutes search](../../app/services/council_profiles/promise_minutes.rb) selects dated passages across Council and committee meetings for each position. The standing Council ledger reserves at most one request per member per cycle. That request produces sourced sentences and promise assessments. The site computes the percentage and tone. An uncertain call retains its reservation. A missing or exhausted allowance leaves the sourced fallback or a still-supported earlier overview available. [Job and resident checks](../../test/integration/council_term_summary_test.rb).
- A dated source review still supported by the evidence can supply a finding
  when the generated comparison omits the position or returns an unusable
  judgment. A pending saved row can recover that review from current evidence
  without a provider call. Positions awaiting an internal check still count as
  open in public scoring. When the generated overview fails validation,
  sourced campaign wording and recorded votes accompany the checked findings.
  [Scoring](../../app/services/council_profiles/promise_follow_through.rb) · [Publication](../../app/models/council_term_summary.rb)
- [Reviewed corrections](../../config/council_promise_reviews.yml) require the
  same election, heading, campaign source and quote, and current archived
  minutes containing the reviewed passages. The weekly job can use a still
  supported review when a draft drops a sourced action. The outcome job also
  respects an exact passage reviewed as context. Tabling stays in the vote
  evidence with an unclear direction on the underlying proposal.

- Campaign intake also carries a comparison heading for a concrete council
  position or a null heading for source-only material. The resident projection
  groups repeat headings within the same election while keeping distinct
  qualifications and original sources. Older extraction results remain usable.
  See [the campaign comparison workflow](resident-workflows.md#res-10--inspect-an-officials-attendance-and-voting-record-p1).

- The vote and issue-evidence jobs share those positions. They compare a repeated
  position once per decision and keep separate verdicts for alternatives in the
  same campaign answer. A prior rejection that explicitly addressed an alternative
  can be reused. A new source can start comparisons with previously saved minutes
  even while its topic matching is awaiting an allowance.
- Project names in the [reviewed positions](../../config/campaign_platform_2024.yml)
  can retrieve other decisions for comparison. A reviewed decision in a specific
  meeting can be excluded for one position or cited directly from its public
  record. Later decisions about the project remain eligible. On the local
  regression, disabling that exclusion returned the unrelated vote to the
  comparison job. Restoring it preserved the later vote on the same project.
- Preview the three expiring seats using the same comparison inputs and the
  existing pricing preflight, for example
  `bin/rails 'council_profiles:comparison_preview[2025-04-16,2026-11-21]'`.
  The inclusive range uses meeting dates. The command reads stored records and
  reports reused comparisons, new work, available estimates for a single attempt,
  held batches and missing minutes. It creates no jobs or spending allowances.
  Refresh the campaign prompt templates from the released revision before
  preparing new production comparisons.

- **Nightly discovery of developments under a position (BG-08 → RES-10).**
  Publishing a minutes recap or packet analysis queues a check for that meeting.
  The existing 11 p.m. reconciliation also checks published analyses in the
  authorized committees, source types and date window. The ordinary meeting
  prompt retains short official passages for agenda items and public input.
  Older recaps can locate a unique agenda heading in the original text.
  A project name, linked topic or overlap with the candidate’s own wording can
  retrieve a passage. The existing comparison job decides the connection and
  requires a quotation from that passage for publication. A corrected source or
  withdrawn recap loses the old evidence. Unchanged positive and negative
  results survive the next nightly run. An explicit historical preview can
  inspect older sources outside the live window.
- New comparisons draw on the existing monthly allowance and registered
  source channels. For comparisons from saved analyses, set
  `live_actions.issue_sources.extract_packets` to `false`, and include the
  intended committees and minutes/packet types. This admits comparisons of saved
  packet evidence while keeping separate packet extraction off. Existing policies
  that selected packets retain their authorized recommendation extraction.
  Once the bundled pricing check expires, nightly reconciliation
  checks the authorized model’s published pricing terms. An unchanged rate
  schedule can be reused through the following day, subject to any promotion
  deadline. Changed terms pause new estimates for that model.
- Local verification on the patch based on `97cf231d` used three archived
  meeting analyses and official minutes with the hand-entered project names
  and council reports removed from the test edition. Retrieval surfaced Paddlers
  Park, Sandy Bay phase three, and the Coenen-Buyeske site as candidates.
  The [nightly integration test](../../test/integration/council_saved_issue_history_test.rb)
  runs discovery, reconciliation, budget admission, comparison, and a later
  member request with simulated external transport. A second run reused the
  result. Corrected minutes published the loss of the project grant.

The [retained quote recovery](campaign-forum-quote-recovery-2026-11-08.md) expands
unambiguous ellipsis excerpts inside one verified speaker's answer. Explicit
recovery reuses saved responses; unchanged statement/topic decisions remain
available while new matching waits for its existing allowance.

The [prepared forum extension](prepared-campaign-forums-2026-11-08.md) reuses this
shared pipeline for externally labeled sources and checks returned quotes against
verified speaker spans. The [full-forum request checks](full-campaign-forums-2026-11-08.md)
extend new prepared requests to 100,000 source characters, with an explicit
32,000-token response ceiling above 50,000 characters. Article limits and the
required spending authorization remain unchanged. Larger sources are retained
and held before provider construction; no text is silently truncated.

- **Start / data:** retained CampaignSourceVersion, populated campaign prompt,
  explicit month/day/run allowances and exact request estimate. No budget means paused.
- **Action:** ExtractCampaignSourceJob analyzes the supplied source once for all
  participants through the existing AI service and shared spending recorder.
  A committed source save queues it when extraction is missing. Nightly discovery
  queues ReconcileCampaignSourcesJob to recover missing or pending intake and
  publish completed cached results. A source paused before transport becomes
  eligible for the nightly pass once an active run covers its exact request.
  Running, uncertain and failed stages are not automatically requeued. Each
  article and forum goes through its own cycle, and reservation is required
  before any paid transport.
- **Required outcome:** original questions, full answer passages, distinct
  statements, conditions/timeframes and gaps remain in one retained result.
  Counts and exact text locations use code. Unresolved attribution/passages flag
  only those statements; location is not semantic or identity validation.
- **Next:** ADM-21 reads the private result for the selected source version.
  The job then validates exact passage locations and unique existing member/name
  aliases, publishing accepted statements for RES-10. Unknown or ambiguous people
  remain exceptions; no member, office or service period is inferred or created.
  Unchanged input reuses completed work; metadata-only changes with identical
  analysis input reuse the result. Corrected text selects fresh analysis, while
  the historical source/result remains available.
- **Failures:** missing/exhausted allowance, malformed output (two attempts max),
  uncertain transport (no automatic redispatch), partial provider completion,
  oversized source, missing participant or continuation, unauthorized reads.
- **Evidence:** [shared extraction verification](shared-campaign-extraction-2026-11-08.md).
  [Member publication verification](member-campaign-records-2026-11-08.md) covers
  current-source projection and cached identity repair. [Automatic update checks](campaign-update-triggers-2026-11-08.md)
  cover source-save triggers and nightly recovery. Paid admission, real-provider
  accuracy and campaign/action comparisons remain subsequent work.
  [Cost planning](campaign-cost-preflight-2026-11-08.md) supplies a read-only
  admin/CLI estimate; actual input-token verification and owner authorization
  remain prerequisites to treating it as a dispatch allowance.
  [Shared issue matching](campaign-topic-matching-2026-11-08.md) adds a separate,
  bounded source-level stage after statement publication. It reuses saved
  statements and approved reusable topics, retains every match or uncertainty,
  and publishes associations only for accepted member statements. The existing
  nightly recovery handles missing/pending matching and cached publication.
  Topic links are not action alignment or outcome findings. The initial topic
  catalog is pinned; new-topic rematching remains unfinished.
  [Direct decision matching](campaign-action-matching-2026-11-08.md) shares each
  meeting's source across unreviewed statement/motion pairs. Negative results
  are cached too. Metadata corrections reuse semantic results; new evidence
  queues preparation through existing publication/recovery paths. No allowance
  means no provider transport. The first slice covers recorded votes only;
  broad-priority assessments, advocacy and coverage-aware inaction remain open.
  [Live action admission](council-live-action-budget-2026-11-08.md) can derive
  bounded day/run grants from an explicit monthly policy for new meetings only.
  It uses a retained conservative estimate method; unchanged work is free, and
  missing/exhausted/revoked allowances, uncertain requests and historical meetings
  remain held. Existing nightly processing recovers eligible paused work; it
  neither renews the month nor resets the two-attempt ceiling.

## BG-09 — Extract shared official issue milestones and actions (P1)

- **Saved motion reuse:** published minutes mover/own-amendment evidence feeds
  recorded work and the existing shared specific-statement matcher, with no new
  extraction request. Minutes publication queues comparison; existing nightly
  recovery covers missed work. Prose-only changes reuse positive and negative
  matches. Ordinary seconds and procedural motions stay outside personal-action
  cards. See [saved-motion checks](council-saved-motion-actions-2026-11-08.md).

- **Routine reuse:** profile issue history reads the existing published minutes
  agenda summaries, topic links and citations. It creates no parallel extraction
  record. Recurring source admission and budget selection exclude a second
  general minutes pass, even under an older minutes-enabled policy. Retained
  supplemental evidence/comparisons remain usable; new missing-fact extraction
  requires a separately bounded run. Selected packet recommendations remain
  separate. See [saved-analysis checks](council-saved-history-2026-11-08.md).

- **Statement comparison extension:** after shared evidence or campaign-topic
  publication, and during existing nightly recovery, new statement/evidence pairs
  enter the existing cached comparison pipeline. Exact retained passages supply
  context; direct and negative results are reused. Source-channel scope and its
  date window apply in addition to shared spending limits. See
  [campaign/issue evidence verification](campaign-issue-evidence-2026-11-08.md).
- **Supplemental start / data:** explicitly selected official minutes or packet document, existing
  approved agenda/topic links, populated prompt and exact month/day/run budget.
- **Action:** `ExtractCouncilIssueUpdatesJob` retains one shared source result;
  existing nightly campaign recovery revisits selected documents and explicitly
  registered live committee/document channels within their authorized date window.
- **Required outcome:** distinct milestones, scope, conditions, source passages
  and event/report dates reach every relevant member without attributing credit,
  grading promises or creating votes. No budget means no transport; unchanged
  input reuses its result and source corrections remove stale projections.
- **Failures / limits:** uncertain/incomplete responses hold; malformed responses
  have two attempts; oversized sources hold intact; changed source/topic inputs
  cannot serve old output. New-source admission requires an explicit monthly
  source policy; it does not enable a historical backfill or discover unsupported
  project/case websites.
- **Evidence:** [shared issue-update verification](council-issue-updates-2026-11-08.md).
  [Recorded-action verification](council-recorded-actions-2026-11-08.md) extends new
  requests with attributed actions. Completed older results reuse unchanged;
  actor resolution on read creates neither people nor service records.
  [Explicit recommendation verification](council-staff-recommendations-2026-11-08.md)
  adds attributed recommendations to the same new request. Exact unchanged-proposal
  comparisons use recorded votes; changed wording and uncertain timing stay unresolved.
  [Registered live-source verification](council-live-sources-2026-11-08.md)
  covers source-specific scope, shared admission, new-topic/source triggers and
  unchanged nightly recovery without an additional schedule.



## BG-10 — Extract shared formal case events (P1)

- **Start / data:** verified formal source with publication-cleared text, known
  subject labels, populated prompt and an explicit exact-request spending run.
- **Action:** source-save or existing nightly recovery prepares one retained
  request for all subjects. Missing/expired allowance holds before transport.
- **Required outcome:** dated procedural events carry exact passages; record type
  constrains possible events. Policy text and ordinary criticism produce no case.
  Identity/service checks apply on every read; unchanged input buys no new analysis.
- **Failures / limits:** two malformed-response attempts; incomplete, uncertain
  or oversized work holds. No automatic discovery of unsupported case websites,
  no default live allowance and no conduct grade. Real-provider interpretation
  accuracy is separate from deterministic contract tests.
- **Evidence:** [formal-record verification](council-formal-records-2026-11-08.md).

## Configured recurring entry points

These are strings in [config/recurring.yml](../../config/recurring.yml), not proof
of production worker execution. Application time zone is Central; runtime
scheduler zone/timing and worker liveness still need verification.

| Entry | Configured schedule | User-visible consequence |
| --- | --- | --- |
| Crawler IP refresh | Every hour at minute 7 | Verified full-reporting access or fail-closed teaser |
| Clear finished Solid Queue jobs | Every hour at minute 12 | Queue history retention; not source/content deletion |
| Topic description refresh | Monday at 3am | Eligible stale generated description; manual text remains protected |
| Meeting discovery | Every day at 11 p.m. America/Chicago | New meeting documents and downstream processing. Tuesday also checks sitting members’ tracked campaign promises for material changes. |
| Knowledge pattern extraction | Monday at 3:30am | New proposed/reviewable background context |
| Homepage topic image refresh | Every 6 hours | Eligible illustrative assets for current topic selection |
| Expired auth cleanup | Every day at 4am | Expired records/context/throttle retention cleanup |

No nightly QA review, workflow-map updater, automatic roster sync, or database
backup schedule appears in this file. This does not establish whether an
external production scheduler exists. Older plan statements that discovery is
unscheduled are superseded as an implementation observation (V-04).

## External boundaries and failure visibility

| Dependency | Affected workflow | Failure evidence / behavior to validate |
| --- | --- | --- |
| City meeting pages/PDFs and organization roster sites | BG-01/02/05, RES-07/09 | Preserve existing evidence; distinguish fetch/check time from publication time; malformed roster cannot erase valid membership |
| PDF tools, OCR, image backend, filesystem/Active Storage | BG-02, ADM-11/13/14 | Original attachment, extracted quality/count/pages, file availability, failed job stage; local missing generated blobs are expected |
| YouTube / `yt-dlp` | ADM-14, BG-03 | URL/metadata/caption status and stage log; SRT recovery keeps recording provenance; historical datacenter-blocking note is not a current availability check |
| Loops transactional delivery | AUTH-01/06/08/12, BG-06 | Provider failures differ from invalid input; intended recipient/template/absolute URL; production template IDs are checked at boot |
| AI/model and embedding providers | ADM-11/12/13/15/16/18, BG-02/03/04 | Retained PromptRun/input, error versus useful result, complete evidence preservation, no paid inspection by default; model/provider values depend on runtime configuration |
| Published crawler range feeds and reverse-proxy configuration | RES-11/12, BG-07 | Refresh validity/expiry, exact identity/IP, trusted forwarding, cache isolation |

Image-generation default migration and request-format checks are recorded in the [October 24 recovery evidence](../testing/2026-10-24-background-job-recovery.md#retired-image-model-follow-up). Existing image records retain their historical model provenance.
| PostgreSQL, cache, Solid Queue workers | All persisted transitions/background work | Transaction outcome, genuine row state, idempotency, queue versus workflow status, stale heartbeat; source inspection cannot verify operational liveness |
| Browser WebAuthn/Turbo/clipboard/share/popups | AUTH-03/04/10/12/13, RES-06, ADM-01/06/07/14 | Real origin, method/CSRF, credential result, copied bytes, cancellation, focus/navigation; unit substitutes do not demonstrate these boundaries |

[ApplicationJob](../../app/jobs/application_job.rb) retries deadlock and specified
network failures and discards deserialization errors. Individual jobs can rescue
and log failures instead; ADM-14's workflow persists a failed status while
catching its exception. Queue completion and `TranscriptImport.completed` must
therefore be interpreted alongside downstream data. Recovery/reruns and
production commands require the repository's existing operational procedures;
this map adds no production authority or new schedules.
