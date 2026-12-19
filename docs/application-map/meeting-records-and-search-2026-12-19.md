# Meeting records, search and personal key checks

December 19, 2026. Local code and tests at `0ae36f2b30cb1c660377ef91f0681103b6300848`
on Ruby 4.0.10, Rails 8.1.4.1, PostgreSQL 18.7 and Chromium 159 with its
matching driver. Evidence from the local copy is separate from the deployment
and live results recorded on the GitHub issues.

## From the city listing to a readable report

BG-01 and ADM-17, [#61](https://github.com/AndreRobitaille/TwoRiversReporter/issues/61).
The [listing tests](../../test/jobs/scrapers/discover_meetings_job_test.rb)
use saved HTML. A separate replay of a city listing recognized 100 distinct
meetings and returned the same IDs on a second pass. A date cutoff returned
no IDs and left the original meeting count unchanged after rollback. An
explicit calendar empty state is also quiet. Removing the table, changing its
class, returning an unexplained empty table or losing all usable dates, titles
or detail links raises a discovery failure. The
[worker and dashboard check](../../test/integration/meeting_discovery_failure_test.rb)
claims a real Solid Queue job, supplies a maintenance page at the HTTP
boundary and verifies the saved failure and Retry control as an administrator.
No live job was failed or retried. A partial listing with valid rows can still
process those rows.

BG-02 and RES-06/07, [#313](https://github.com/AndreRobitaille/TwoRiversReporter/issues/313).
The [mixed PDF checks](../../test/jobs/documents/mixed_packet_test.rb) use
Poppler 26.11 and Tesseract 5.5.5. They exercise a labelled scan, an image-only
page, native text and a blank. The recap test captures the actual request
with a synthetic provider response and checks that the topic receives the
attributed account and its separate page references. A failed second scan
preserves the previous text and queues no partial summary. A successful
retry publishes once. Selection looks for fewer than 200 usable non-space
characters and an embedded image of at least 100,000 pixels. That heuristic
can miss tiled scans and images on dense pages.

A separate staged replay used the [November 16 packet](https://mccmeetings.blob.core.usgovcloudapi.net/tworivrswi-pubu/MEET-Packet-3480a4b04f4740aa9c3e1885b474f0ee.pdf)
and [minutes, page 3](https://mccmeetings.blob.core.usgovcloudapi.net/tworivrswi-pubu/MEET-Minutes-3480a4b04f4740aa9c3e1885b474f0ee.pdf#page=3).
All 61 physical pages stayed in sequence. Only pages 36–38 and 53–61 gained
text, with 96,690 characters increasing to 112,591. The second extraction
changed no pages and queued no work. The recap and both relevant topic
records distinguish staff's repainting description from the application
for a $25,600 back roof and the contractor's $36,812.89 estimate for three
flat roofs. The withdrawal left the council with no action on the request.
These checks included a separate, approved generation run. A local transaction
replayed the exact provider responses through the normal publication checks,
first with rollback and then with a commit. Each pass compared the recap,
ten topic digests, ten briefings and one dependent preview against reviewed
results. A further replay found no changes. No broad archive run was needed.

## Finding the issue and following a vote

RES-03/05/06/11, [#31](https://github.com/AndreRobitaille/TwoRiversReporter/issues/31)
and [#102](https://github.com/AndreRobitaille/TwoRiversReporter/issues/102).
[Search checks](../../test/integration/resident_search_test.rb) cover names,
aliases, descriptions, agenda and document matches, capped related links,
a withheld headline and canonical meeting selection. In the local copy,
`26-191` reached the November 16 request before a December 7 packet mention.
The first record linked to both related topics. A search for `flat roof`
also reached the newly readable packet. The existing API retains its own
search contract.

[Roll-call checks](../../test/integration/meeting_roll_calls_test.rb) trace
stable agenda IDs, rewritten titles, conflicts and a legacy section. The
April 15 recreation board's stormwater motion at meeting 173 showed six
named yes votes and Tom Lawler's no vote, separate from the stewardship
proposal. Meeting 268 retained eight links. Meeting 323 distinguished the
two officer elections. The tests cover a gated visitor, a signed-in reader,
a withdrawn recap and a cancellation. A mobile journey follows the matching
meeting and a voter's profile. Local Chromium checks covered 320, 390 and
1280 pixels and the search layout around the navigation breakpoint.

[#147](https://github.com/AndreRobitaille/TwoRiversReporter/issues/147).
The [topic model test](../../test/models/topic_test.rb) uses a name with an
apostrophe, checks both PostgreSQL bind values and verifies the order of
the two closest matches.

## Issuing, using and revoking one key

AUTH-13/14 and RES-13, [#184](https://github.com/AndreRobitaille/TwoRiversReporter/issues/184).
[ApiKeyJourneysTest](../../test/system/api_key_journeys_test.rb) runs
`test_owner_copies_a_new_key_reads_a_topic_then_revokes_only_that_bearer`.
A signed-out browser signs in through the captured email, enters settings,
creates a named 30-day credential and copies it with the shipped control.
The test checks the session context, CSRF setting, stored owner, digest,
expiry, secret-free audit data and later metadata. A cookie-free loopback
request reads a distinctive topic and updates last use. Turbo confirmation
persists revocation. The same bearer gets 401 and a second owner's still gets 200.

The test uses a disposable test database and a local browser. Only outbound
email delivery and the clipboard permission grant are simulated. Clipboard
read/write uses Chromium's native API. Cleanup clears the clipboard and
resets the permission grant. The test avoids secret-valued failure messages
and disables failure screenshots. No production key, external delivery or
paid service is involved. Existing HTTP tests cover denied settings access
and bulk revocation separately. GitHub CI lists each method in the browser
step so the run can be checked against the exact PR revision.

## Execution and defect detection

These local commands ran serially against the test database.

```sh
rails-check test \
  test/jobs/documents \
  test/services/ai/open_ai_service_analyze_meeting_test.rb \
  test/jobs/summarize_meeting_job_test.rb \
  test/jobs/scrapers/discover_meetings{_job,_committee}_test.rb \
  test/jobs/scrapers/full_pipeline_refresh_job_test.rb \
  test/models/topic_test.rb \
  test/integration/meeting_roll_calls_test.rb \
  test/integration/vote_profile_navigation_test.rb \
  test/integration/council_term_summary_test.rb \
  test/controllers/meetings_gated_items_test.rb \
  test/helpers/meetings_helper_test.rb \
  test/controllers/settings/api_keys_controller_test.rb \
  test/integration/resident_search_test.rb \
  test/controllers/topics_index_gating_test.rb \
  test/controllers/meetings_controller_test.rb \
  test/controllers/anonymous_leak_sweep_test.rb \
  test/controllers/api/resident_api_test.rb \
  test/controllers/search_metadata_test.rb \
  test/integration/meeting_notice_reconciliation_test.rb \
  test/integration/meeting_discovery_failure_test.rb \
  test/jobs/reconcile_campaign_sources_job_test.rb \
  test/models/prompt_run_test.rb
CHROME_BIN=/usr/bin/chromium rails-check test \
  test/system/resident_navigation_journeys_test.rb \
  test/system/meeting_card_dates_journeys_test.rb \
  test/system/council_briefing_withdrawal_journey_test.rb \
  test/system/api_key_journeys_test.rb --verbose
rails-check test
CHROME_BIN=/usr/bin/chromium rails-check test:system --verbose
```

The focused suites passed 353 application and 14 browser tests. The full
runs passed 2,859 application tests with 22,414 assertions and 66 browser
tests with 1,813 assertions. Neither full run skipped a test. RuboCop,
Brakeman, both dependency audits and validation of 23 prompts passed.

For each row, the relevant test file passed before a temporary fault, failed
at a behavioral assertion with that fault and passed again after restoration.
Faults ran one at a time in the isolated local checkout with `rails-check test`
and the test path. Browser checks used local Chromium and `--verbose`.

| Temporary fault | Detected outcome |
| --- | --- |
| Supplement only completely blank scan pages | The labelled page lacked roof text and the recap request lost evidence. |
| Allow an unrecognized listing to succeed | The expected exception and persisted worker failure disappeared. |
| Sort similarity ascending | The closer quoted name came second. |
| Suppress standalone motions or repeat a generic label | Voter links or the specific motion wording disappeared. |
| Remove the anonymous meeting gate | Names leaked into the gated response. |
| Suppress meeting results or remove the related-topic restriction | A supporting record disappeared or a third topic leaked. |
| Write different text to the clipboard while reporting success | The actual clipboard value failed the comparison. |
| Omit the persisted revocation | The owner still had an unrevoked token on reload. |
