# December 15, 2026 meeting notices

Residents need one reliable start time for the development boards and a clear answer about whether the Council meeting is still happening. The calendar and topic disagreed about the Council meeting, and the development boards appeared twice.

This covers BG-01/02/04 and RES-01–06/08/09/13 under the [meeting identity and cancellation contract](../DEVELOPMENT_PLAN.md#meeting-identity-and-cancellation). The running image and local base were `ced5f35f5824453e5a944947fd1ef73ad169755b`. The fixes below are local changes to that base. No release, production writes or paid generation were performed.

## Live trace

Times below are Central. On December 15 shortly after 10 a.m., one verified release session showed the running image label, tag and proxy target agreed. The container started December 12 and had zero restarts. Puma had two web workers and embedded Solid Queue 1.7.2. The process list, recent queue heartbeats and registered recurring task agreed with the files inside the container. One worker listened on all queues with three threads, alongside a supervisor, dispatcher and scheduler. The scheduler runs `Scrapers::DiscoverMeetingsJob("nightly")` at 11 p.m. America/Chicago with a 90-day lookback.

- Recurring execution 90206 started December 14 at 11:00:00.010 p.m. and finished at 11:00:01.856. All 59 page jobs and 156 download jobs finished by 11:00:11.584. The only failed execution found in ten days was an unrelated December 5 Council history job. A finished queue row alone cannot establish a successful HTTP fetch. Both the parser and downloader can catch and log errors.
- Only the latest discovery execution remained in the queue. Hourly finished-job cleanup was active. The current container's 10 MB log rotation left logs starting December 15 at 5:51 a.m., including later resident requests. The retained prior containers also lacked the relevant overnight intervals. There was no separate Rails log in the running container. Original listing HTML, city edit times, the old Drupal node IDs and individual HTTP response codes for those runs are unknown. The city calendar export returned 403. The current response's HTTP modification time cannot date the cancellation.
- The prior local snapshot had #548 scheduled at the same instant at the old city URL ending in `special-meeting-14`. That URL now returns 404. The [city index](https://www.two-rivers.org/meetings) and [current notice](https://www.two-rivers.org/citycouncil/page/city-council-special-meeting-canceled) show the December 15, 6 p.m. cancellation, Drupal node 12139. The current detail no longer links the agenda. The cancellation was already present by the December 14 discovery update. There is no basis for assigning a reason, new date or outcome.

### Why two development board listings survived

Both rows have committee 7, identical names and the [same city URL](https://www.two-rivers.org/bc-bidc/page/business-and-industrial-development-committee-community-development-authority-57). The current city detail is node 12109. The meeting table stored the URL and start, with no separate city node ID or listing revision log.

| Recorded event | Evidence |
| --- | --- |
| December 1, 11 p.m. | #543 created for December 15 at 5:15 p.m. Page marker set two seconds later. No documents, versions, agenda items, appearances or generated summary. |
| December 10, 11 p.m. | #549 created for December 15 at 5 p.m. First page marker set about a second later. |
| December 11, 9:02 a.m. | Last-Modified for the [BIDC/CDA PDF](https://mccmeetings.blob.core.usgovcloudapi.net/tworivrswi-pubu/MEET-Agenda-092ee6965c1d4eb39a972c59eb7f8017.pdf). Its first line gives 5 p.m. The 5:15 p.m. in item 11 belongs to January 26, 2027. |
| December 11, 11 p.m. | #549 documents 1713/1714, Municode ID `092ee6965c1d4eb39a972c59eb7f8017`. One PDF version 468, text version 509, blob 2786. Current city PDF matched the stored SHA-256 beginning `f06c03f103`. There were 22 agenda items and six appearances across four topics. |
| December 11–12 | Preview 682 was withdrawn for changed topic context, then recovered. Audit events 175–177 record that separate process. |
| December 14, 11 p.m. | Page job 90213 selected #549. Downloads 90229/90230 targeted 1713/1714. The PDF check advanced without a new revision. No page job selected #543. |

[Discovery](../../app/jobs/scrapers/discover_meetings_job.rb) takes the start from the calendar row's date attribute before reading any agenda. The old lookup and lock used the exact start, so a different time missed the original row. Each later import revisited only the listed time. The first successful page marker stays fixed on repeated checks. There was no comparison against missing prior listings or warning for that time change. Exact-time display grouping then exposed both rows. The first row predates the agenda by nine days. The original 5:15 city listing cannot be independently reconstructed from the retained records.

### Why the Council prediction survived

#548 was created December 9 at 11 p.m. On December 11 the original PDF was last modified at 9:09 a.m. and collected at 11 p.m. Document IDs 1711/1712 share Municode ID `5f6d5e87f2544d03aab7faee9b328f57`. PDF version 467, text version 508 and blob 2785 retain the original agenda, SHA-256 beginning `ca1f42b0dc`. The city blob URL now returns 404. Both meetings' HTML document rows lacked fetched bytes. Their presence does not establish a successful download.

Topic extraction 21827 linked items 8814 and 8815 to #1037. Preview 681 was saved at 11:05:16 p.m. Briefing analysis 21833 and rendering 21834 produced briefing 526 at 11:05:52 p.m., with #548 as trigger and in its source catalog. The predictions occurred in both headlines, structured Watch/Story, the timeline and Markdown. Its last PDF check was December 13 at 11 p.m.

On December 14 at 11:00:00.373 p.m. discovery updated the title, status and URL of #548. Page job 90211 ran from .375 to .736. There were no download jobs for 1711/1712 that night. The current detail also has no agenda links. The calendar and meeting page already selected a cancellation message instead of preview 681. The preview remained stored. No document replacement, briefing withdrawal, regeneration or subsequent prompt run for the topic occurred. Nightly preview recovery looks for already withdrawn agenda summaries. The Monday description refresh and six-hour image refresh do not regenerate topic briefings. No job checked a briefing against a changed meeting status.

The topic's upcoming query and generation inputs admitted canceled future appearances. Public HTML returned the saved predictions in Watch, Story, Coming Up, Record, metadata, home, topic cards/search and Council activity. The live topic response used private revalidation with max-age zero. A fresh request and a local read from the restored database showed the same stale fields. No cache flush was needed.

## Bounded review

The 90-day window through the last listed date, January 12, 2027, contained 62 stored meetings. The city returned 59. Six were canceled or lacked a quorum (#286, #294, #302, #318, #546 and #548). Only #548 had linked topic appearances or a dependent briefing. Checks of published dates and body names found no second confirmed prediction. Other candidates concerned 2024 events or the #302 no-quorum report.

The other two stored rows absent from discovery were #285 and #299. Both remained in the [November archive](https://tworiversmatters.com/meetings/archive/2026/11) with old upcoming statuses. #285 on November 2 shares a URL with #312 on December 7. The current page is for December 7. #299 has a dead link and a similar November 5 joint meeting #303 at the same time with a different name and URL. These are possible stale notices. Neither pair proves a same-source, same-day time revision. They were left unchanged. No evidence showed a prior deletion and later recreation of any of the three missing rows.

## Local repair and release steps

The [repair](../../app/services/meetings/reconcile_notices.rb) requires explicit IDs. Only an empty, uncanceled notice for the same city URL, group and local date can be linked to the agenda-backed meeting. The original row keeps its time and associations. Normal single-record revisions reuse the ID, preserve superseded starts in processing state, and move matching appearance timestamps. A previously superseded time is ignored on replay. A genuine return to that exact old time would need source review.

[Cancellation withdrawal](../../app/services/topics/withdraw_cancelled_briefings.rb) runs in the discovery transaction, locks topic owners and marks the affected analysis withdrawn. Later announcement and briefing jobs recheck eligibility. The calendar retains the cancellation. Topic and API upcoming lists exclude it. The topic shows a linked notice for upcoming and recent cancellations, using the calendar's 21-day recent window. The original generated text and timeline remain stored. Until a fresh supported full briefing is available the public record shows meeting links and decisions. The canceled meeting uses the retained version of its PDF under the usual access gate.

The staged restore excluded auth, application, audit and queue data, scrubbed user fields and preserved the prior development database. The unused vector extension was omitted after checking application column types. The local counts matched 544 meetings, 715 topics, 1,711 documents and 400 briefings.

For a separately authorized release use the [deployment guide](../DEPLOYMENT.md) and verify the new image and migration `20261215160600`. Run the following inside the app environment through the existing release session. Review the preview against current evidence before applying. These are also the local replay commands.

```sh
SUPERSEDED_ID=543 CANONICAL_ID=549 CANCELLED_ID=548 bin/rails meetings:reconcile_notices
APPLY=true SUPERSEDED_ID=543 CANONICAL_ID=549 CANCELLED_ID=548 bin/rails meetings:reconcile_notices
APPLY=true SUPERSEDED_ID=543 CANONICAL_ID=549 CANCELLED_ID=548 bin/rails meetings:reconcile_notices
```

The preview rolled back. The first local pass linked #543 to #549, withdrew #526, superseded image #405 and recorded one audit event. The second reported no changes. Fingerprints agreed across both passes. Document and summary identities, 3,904 appearances, 5,756 votes, 468 source versions and the original briefing payload were retained. There were no new prompt runs or queued jobs.

Repeat the page checks below on production after release and replay. Confirm the archived agenda opens and the next discovery run selects the expected notices. The local database sync excludes attachment files. The retained PDF's metadata and original text were verified. A synthetic PDF exercised the actual archived download and anonymous gate. Production file availability remains unverified.

## Execution evidence

Ruby 4.0.10, Rails 8.1.4.1, PostgreSQL 18.7, Chrome/ChromeDriver 159. `git pull --ff-only --no-rebase`, `bin/release check`, one `bin/release session` through read-only verification and cleanup, `bundle check`, `bin/rails db:migrate`, `bin/rubocop -A db/schema.rb` with unrelated schema ordering removed, and `RAILS_ENV=test bin/rails db:test:prepare` were run.

```sh
PARALLEL_WORKERS=1 bin/rails test test/integration/meeting_notice_reconciliation_test.rb test/jobs/scrapers/discover_meetings_committee_test.rb test/jobs/scrapers/parse_meeting_page_job_test.rb test/jobs/scrapers/full_pipeline_refresh_job_test.rb test/jobs/topics/generate_topic_briefing_job_test.rb test/jobs/topics/update_topic_briefing_job_test.rb test/jobs/summarize_meeting_job_test.rb test/models/meeting_test.rb test/controllers/{home,meetings,topics,meeting_archives,sitemaps}_controller_test.rb test/controllers/{topics_show,meetings,meetings_index}_gating_test.rb test/controllers/api/resident_api_test.rb test/services/meetings/window_duplicate_cleanup_test.rb test/services/scrapers/pipeline_repair_sweep_test.rb test/integration/council_briefing_withdrawal_test.rb test/models/agenda_item_topic_briefing_test.rb test/models/meeting_document_version_test.rb test/controllers/topics_index_gating_test.rb test/controllers/topics_card_gating_test.rb test/jobs/topics/generate_description_job_test.rb
bin/rubocop
```

- 348 tests, 2,347 assertions, zero failures, errors or skips. RuboCop checked 1,031 files with no offenses.
- The [new tests](../../test/integration/meeting_notice_reconciliation_test.rb) passed in isolation before and after seven separate faults. Removing revised-time matching created a new ID, bypassing the URL check allowed an unrelated replacement, ignoring retired starts changed the timestamp, skipping withdrawal left the publication active, removing the API guard returned one upcoming appearance, bypassing the archive returned the dead external link and removing the gate exposed the archived URL. Each selected test failed its intended assertion with no errors.
- Local Rails runner checks exercised `Scrapers::DiscoverMeetingsJob.perform_now("nightly")` twice with the real city listing and `ParseMeetingPageJob.perform_now` for all three IDs. Downstream queues were captured with the test adapter and the enclosing transaction rolled back. Each pass selected the same 59 IDs, including #548 and #549, queued downloads only for 1713/1714 among the targets, and produced no meeting, targeted document, audit, briefing or prompt changes. Future city edits, third-party downloads and AI delivery were not simulated as successes.
- Open-mode HTTP and headless Chrome at 390 and 1280 pixels checked the index, #543 redirect, #549 and agenda, #548 cancellation, #1037 and topic search. HTTP also checked home, metadata, Council, meeting search, sitemap, both development boards and the December archive after the meeting time. A synthetic local bearer exercised the date list, canonical ID, documents, canceled detail, topic, appearances, search, home and Council. The list returned #318, #548 and #549. #1037 retained 56 appearances across 43 meetings and three decisions, with zero upcoming appearances. No stale Dec. 15 prediction remained in the checked responses.

## December 18 briefing reruns

ADM-16 → BG-04 → RES-04. The production log showed a manual rerun for topic
#1037 with canceled meeting #548. The job stopped before generation. A new
admin request now chooses the latest eligible meeting. A delayed job whose
own meeting was canceled still stops.

Local changes on `9a1826026c4bf7e361c763220e90da5af2b9feb8`, Ruby 4.0.10,
Rails 8.1.4.1, PostgreSQL 18.7 and Chromium/ChromeDriver 159.

```sh
PARALLEL_WORKERS=1 bin/rails test test/controllers/admin/job_runs_controller_test.rb test/jobs/topics/generate_topic_briefing_job_test.rb test/jobs/topics/update_topic_briefing_job_test.rb test/integration/meeting_notice_reconciliation_test.rb test/integration/council_briefing_withdrawal_test.rb test/controllers/topics_controller_test.rb test/models/meeting_test.rb
CHROME_BIN=/usr/bin/chromium PARALLEL_WORKERS=1 bin/rails test test/system/admin_maintenance_journeys_test.rb test/system/council_briefing_withdrawal_journey_test.rb
RUBOCOP_CACHE_ROOT="$PWD/tmp/cache/rubocop" bin/rubocop
```

- 105 application tests with 683 assertions and 5 browser tests with 131
  assertions passed without skips. RuboCop found no offenses in 1,031 files.
  In an isolated test copy, replacing `Meeting.not_cancelled` with
  `Meeting.current_notices` broke both [controller checks](../../test/controllers/admin/job_runs_controller_test.rb)
  and the [browser rerun](../../test/system/admin_maintenance_journeys_test.rb)
  on the count or meeting ID. All three passed before and after the fault.
- On the scrubbed snapshot, a local Rails runner submitted the admin form for
  #1037 and executed the queued job for #545. The input contained 10 previous
  analyses, five recent items and no upcoming meetings. Neither #548 agenda
  item entered those five. Replaying saved responses with simulated embeddings
  restored Story, Watch and 12 timeline entries on a fresh request. The three
  decisions and cancellation notice remained. The transaction rolled back.
  No paid generation, production repair or deployment was performed.
