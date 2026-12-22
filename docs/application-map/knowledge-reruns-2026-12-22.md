# Reusing verified background when analysis runs again

Residents need to know who reported the outcome after a recording ended,
what remained conditional and what the city account left out.
The December 22 owner request,
[topic governance](../topics/TOPIC_GOVERNANCE.md) and
[knowledge design](../superpowers/specs/2026-04-09-auto-knowledge-extraction-design.md)
govern this change. It affects BG-02 through BG-04, ADM-11 and the shared
retrieval in ADM-12. RES-04, RES-06 and RES-07 consume the results.

## Scope

- Keep the report once in an active, approved, available manual
  `KnowledgeSource` note. Set its meeting, date stated, verification date,
  title, attributed body and URL. Keep reviewer details in verification
  notes. Only the title, date, origin and body enter the formatted context.
  The existing admin form does not assign meeting or topic relationships.
- [Retrieval](../../app/services/retrieval_service.rb) reads that body
  directly for the assigned meeting. A verified `KnowledgeSourceTopic`
  link gives it priority in that meeting's topic digest and the topic's
  rolling briefing. Ordinary indexed background still requires a topic link
  for topic retrieval. A report remains background when a recap or digest
  is replaced. Recording gaps cannot establish votes or private deliberations.
- [Meeting publication](../../app/jobs/summarize_meeting_job.rb) rechecks
  the selected notes before saving. [Topic dependency checks](../../app/services/topics/generation_evidence.rb)
  include the current assigned body and retrieval limits. Reindexing a
  direct note alone neither duplicates the text nor forces a new analysis.
  Edits or withdrawal affect subsequent analysis. Existing published prose
  stays in place until refreshed. Historical runs that exclude knowledge
  still do so.
- A recap can give a dated, attributed follow-up in a separate headline
  sentence. The meeting record, votes and official source catalogs stay
  separate. Topic digests carry follow-up into their analysis and rendering.
  Briefings use the current story and update outstanding questions.
  The extraction job omits the recap headline and passes existing knowledge
  only for duplicate checking. Undated patterns show their inference date.
  [Admin answers](../../app/controllers/admin/searches_controller.rb) use
  the same source labels with numbered citations.
- [Extraction](../../app/jobs/extract_knowledge_job.rb) shares a 25,000-character
  budget between minutes and the recording transcript. A third is reserved
  for discussion, with unused space available to the other source. Long
  minutes keep the start and end with an omission marker. Of 28 meetings
  with both sources in development, 27 kept all minutes and two kept the
  full transcript. The input can miss useful later discussion. Both consumed
  documents carry receipts. The source meeting's ID, body and local date
  accompany the summary. Triage receives the meeting ID and stated date.
  A quoted action can predate that meeting. An exact repeat in the response
  or in the same meeting's available notes is skipped after whitespace normalization.
  Inactive copies are compared locally. Paraphrases still need review.
- The standard and knowledge-only template tasks share
  [prompt definitions](../../lib/prompt_template_data.rb). Extraction and
  pattern detection request structured entries. Triage must return one
  decision for each pending ID. Its single duplicate search uses proposal
  titles and topic names. [Validation](../../app/services/knowledge/response.rb)
  distinguishes an empty result from a wrong response shape. New entries
  still go through the existing proposal and review jobs.

## Retrieval measurements

The sanitized December 22 restore held 742 knowledge sources and 821
search chunks. The first two passes added 36 links for 27 entries and
317 links for another 179. The latter covered all 243 remaining unlinked
retrievable extracted notes. Of the 317 links, 146 matched an exact agenda
item, 16 matched another item at the same meeting and 155 followed from
the source where the meeting lacked that tag.

The subsequent editorial review corrected 22 of 26 disputed accounts and
kept the other four through existing notes. It deactivated the 21 identified
duplicates, corrected ten connected accounts, and deactivated 11 additional
duplicates and 14 unsupported or repeated inferences. First-hand accounts,
relevant disagreement, later outcomes and independently reported details
survive with dates and attribution. An official summary can conflict with
another record. An unexplained abstention does not establish motive.

On a clean copy the combined operation adds 408 links for 227 historical
entries across 146 approved topics. It restores 41 meeting references,
revises and reindexes 32 notes and deactivates 50. Four links from earlier
passes on since retired entries are skipped on a clean copy. The separately
assigned manual follow-up adds one note and two links. Of the original 243,
200 are active with topics, 15 still lack a close match and 28 are inactive.
All 233 active extracted notes now have a meeting and a matching local date.

The resulting 288 retrievable sources include 50 manual notes and five
patterns. There are 476 eligible note-topic pairs across 149 of 335 approved
topics. The last column counts topics where all manual and document-derived
items fit. Repeated appearances of a note on different topics count separately.

| Item limit | Body characters | All items fit | All direct items fit |
| ---: | ---: | ---: | ---: |
| 5 | 6,000 | 125 of 149 | 127 of 149 |
| 7 | 7,000 | 136 of 149 | 137 of 149 |
| 8 | 7,500 | 140 of 149 | 140 of 149 |
| 9 | 7,500 | 142 of 149 | 142 of 149 |
| 10 | 7,000 | 141 of 149 | 142 of 149 |
| 10 | 7,500 | 142 of 149 | 143 of 149 |
| 10 | 8,000 | 142 of 149 | 143 of 149 |
| 12 | 7,500 | 145 of 149 | 145 of 149 |

The seven direct notes on one affected topic total 7,172 characters.
The earlier 7,000-character trial dropped one in a saved-vector replay.
The ten-item, 7,500-character budget keeps those seven together. Increasing
the count to twelve fits the direct entries on two additional topics. Labels
sit outside the body budget. Prefer whole entries, newest verified assignments
first, then manual and document-derived notes, then inferred patterns.
Global meeting search still has ten slots.

Only seven topics needed a query embedding to rank competing candidates.
Using their 101 stored vectors as trial queries with the same ten-item
budget, giving direct accounts priority kept more of them than similarity
alone in 28 cases and the same number in 73. This measures delivery of the
inputs. The quality of a live model's conclusions remains untested.

## Operational use

Run `bin/rails topics:backfill_knowledge_sources` to preview possible
associations for eligible, unlinked extracted notes. Check each fact against
the document and its matching substantive agenda item. Supply
`REVIEWED_LINKS=source_id:topic_id,...` using numeric IDs to preview the
reviewed list. Add `APPLY=true` to write those pairs in one transaction.
Existing links are skipped. A blocked or unrelated target aborts the batch.

The standard task requires an agenda tag in the same meeting. The separate
December review used a private data file for individually checked passages,
including cases with missing agenda tags. The replay checks source content,
original links, local date, meeting identity, document text, supporting
agenda items when present, and approved topic names. It checks
surviving accounts and content-bound search vectors before applying
associations, corrections and retirements in one transaction. It never
creates an agenda tag or a summary receipt.
Keep this file outside Git and the deployment image. Code deployment and
the database changes are separate operations.

After an authorized release, review a `prompt_templates:sync_selected`
plan for `analyze_meeting_content`, `analyze_topic_summary`,
`render_topic_summary`, `analyze_topic_briefing`, `render_topic_briefing`,
`extract_knowledge`, `triage_knowledge`, `extract_knowledge_patterns` and
`knowledge_search_answer`.
Apply with the reviewed fingerprints and validate. Editorial rows and links
require a separate data operation. A topic reanalysis updates topic work.
Use the full meeting summary path to refresh the recap too.

## Local verification

December 22, 2026 on the working tree based on
`6b08bb1475b96981080dcb947078d674e4b65099`, Ruby 4.0.10 and PostgreSQL 18.7.

- [Pipeline tests](../../test/integration/knowledge_pipeline_test.rb)
  exercise request construction, persisted prompt runs, proposals, indexing,
  approval, future retrieval and separate follow-up rendering with controlled
  chat responses. [Retrieval tests](../../test/services/retrieval_service_test.rb)
  check positive content before removal, stale index rows, duplicate positions,
  private fields, scope, caps and a background-search timeout.
- [Generation tests](../../test/jobs/topics/generation_evidence_test.rb)
  cover pre-index changes, reuse, deactivation and a correction during generation.
  [Template](../../test/tasks/prompt_templates_rake_test.rb) and
  [operator task](../../test/tasks/topics_rake_test.rb) tests exercise both
  refresh routes, dry runs, rollback and repeat application.
- An offline development replay ran the full meeting job and both briefing
  jobs, then re-extracted topics with a corrected note. The report appeared
  once in each of five analysis prompts and stayed out of the official
  evidence and unrelated topic prompts. Reindexing alone caused zero new
  briefing calls. A transaction rollback preserved the existing analyses.
  Saved replies and a saved vector replaced provider traffic. The latest
  ten retained meeting extraction responses and ten pattern responses all
  failed the expected response contract. Eight meeting responses grouped
  83 suggestions under `facts`. These suggestions were never reviewed as
  knowledge entries and were left untouched.
- A separate offline replay supplied controlled answers with a dated
  follow-up. HTTP requests returned 200 and displayed it once in the open
  meeting lede and each topic story. The official timelines remained separate.
  Gated responses withheld the follow-up and preserved the permitted watch
  text. The local transaction restored open mode and the earlier analyses.
- Two isolated faults were introduced one at a time after passing tests.
  Omitting unindexed notes from the dependency check left one generation
  instead of two. Silently treating an unexpected facts array as empty failed
  the expected exception assertion. Both tests passed after restoration.
  Prompt delivery and simulated responses cannot guarantee the model's prose.

The final data rehearsal ran in three isolated PostgreSQL tables on the
pre-review snapshot. All 50 retired accounts were individually retrievable
at the normal meeting limit before the change. The preview found 408 new
links, 41 meeting associations, 32 revisions and 50 retirements. A changed
title, conflicting meeting, missing active survivor and changed original or
completed vector each failed closed. An injected late index error rolled
back the entire transaction. Applying twice yielded the reviewed result
and then zero changes. An isolated import of the separate article with
a different generated ID worked before indexing, rejected a different
environment, changed text and changed link, and skipped a repeat.

Development checks compared all 743 sources, 710 associations and 821
indexed rows. Only 32 index rows changed. All 408 pairs reached the correct
topic candidates. All 82 stored-vector probes at the normal meeting limit
excluded inactive records. Every revised account could retrieve itself.
Pattern input contained all 282 nonblank direct account bodies. The
extraction check used five meetings, including a proposal identical to a
retired note that was skipped. The local date was present alongside a
conflicting minutes heading. A temporary copy without the later minutes
kept both an April packet date and its reprinted March action. Three trial
proposals reached triage with their original IDs and local dates. The
controlled reply blocked all three and the transaction was rolled back.
The verified report remained first among seven and three topic notes
in the two follow-up prompts.

The focused `rails-check test` run covered knowledge extraction, triage,
patterns, dependency checks, the pipeline, retrieval, prompt and topic
tasks, topic generation evidence, search, answers and meeting summaries.
All 147 tests and 966 assertions passed (seed 30840).

Additional controlled defects and positive checks ran in the test process
only. A 7,000-character cap triggered an unnecessary embedding at the
7,500-character boundary. A nine-item cap returned nine where ten fit.
Dropping the transcript receipt failed the expected document ID assertion
(seed 8038). Omitting the active filter let an inactive body into the next
admin answer request (seed 12347). Dropping the date from review left the
meeting ID intact but the expected local date missing (seed 63212).
The restored tests passed. A long-minutes case first failed because the
discussion was missing. The corrected input
includes both that discussion and the final action.

The final `rails-check test` run passed 2,878 tests and 22,720 assertions
(seed 48541). Then `rails-check test:system` passed 66 browser tests and
1,813 assertions (seed 16321). Both had zero failures, errors or skips.
The browser suite includes the existing withdrawal journey. The specific
follow-up page checks used local HTTP requests. `bin/rubocop` found no
offenses in 1,043 files. `bin/rails prompt_templates:validate` found all
23 required templates. The selected sync plan showed nine unchanged. Only
the 32 corrected note bodies were sent for paid embeddings. The replay
uses those saved vectors. No production write, publication, live generation
or historical regeneration was performed.
