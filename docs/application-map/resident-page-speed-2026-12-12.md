# Resident page speed and automated illustrations

December 12, 2026. The owner asked for quicker pages without losing readability,
image detail or automated publishing. The [meeting index](../superpowers/specs/2026-04-12-meetings-index-redesign-design.md),
[illustration lifecycle](../superpowers/specs/2026-06-14-generated-civic-images-design.md),
[public access](../superpowers/specs/2026-07-24-tiered-public-access-design.md) and
[design system](../plans/2026-03-28-atomic-design-system-spec.md) govern the
affected parts of RES-01 through RES-06, RES-08 through RES-11, BG-02/04 and ADM-13.

## What residents get

- [Meetings](../../app/controllers/meetings_controller.rb) resolves duplicate listings in batches
  and loads summaries, document types and topics for the displayed page. A cancellation can
  still supersede the listing that matched the search. Topics tied on impact and activity
  keep a consistent order within an agenda item.
- [Public scripts](../../app/javascript/resident.js) load a controller when its controls appear,
  including on a Turbo visit. The admin entry point still loads its full set. The sampled
  public pages went from 30 initial scripts to five or six.
- [Illustration cards](../../app/helpers/generated_images_helper.rb) offer 132, 264 and 396 px
  WebP files for a 132 px slot. Browsers select one. Active Storage creates a size on first
  request and reuses it. A changed attachment supplies new URLs. This adds some first-request
  processing and storage for up to two smaller sizes per image. The 396 px lead image,
  800 px article image, original sharing file and WebP quality of 82 stay intact.
- The existing [six-hour topic refresh](../../config/recurring.yml),
  [topic briefing](../../app/jobs/topics/generate_topic_briefing_job.rb) and
  [meeting summary](../../app/jobs/summarize_meeting_job.rb) triggers still use the same jobs.
  No provider model, schedule or generation budget changed. No backfill is required.
- Public labels have stronger contrast, section headings follow the document structure,
  and video and vote links have more tap space. The existing typefaces remain. The local
  fallback and a fixed search-field line height reduce movement during font loading.
  Member headers reserve room for a portrait and allow taller photos to expand the row.

## Measurements

The public site was running `36505c6dfb2d6501e61317ddfab8b25b8a367e37`. Lighthouse
13.8.0 and Chromium 159.0.8154.58 tested anonymous mobile and desktop loads, with
analytics collection blocked. The public PageSpeed API returned HTTP 429. These are
lab measurements, with no field INP or population-level [Core Web Vitals](https://web.dev/articles/vitals)
claim. Live mobile performance ranged from 90–100 and desktop from 96–100. The
slowest mobile largest contentful paint (LCP) was 2.09 s. The Meetings list reached
0.116 cumulative layout shift (CLS) on desktop. Live accessibility scores were 89–97.
Separately, the eight non-search paths below plus `/committees`, `/about`,
`/meetings/archive` and `/session/new` returned HTTP 200 at 390 and 1350 px.
The live and local probes recorded no HTTP errors in loaded resources, uncaught
page errors or horizontal page overflow. They excluded analytics.

The local comparison used the same revision before and after the working changes,
Rails test mode behind Thruster and one sanitized snapshot. The 159 ready illustrations
had attachment records. The local copies lack generated-image files, so both runs used
the same synthetic 1536 × 1024 JPEGs in a separate database. The size differences
depend on the artwork. Local timings exclude production network and server conditions.
The required development refresh kept the previous database and omitted the unavailable
pgvector extension. No column required it. The document search uses PostgreSQL's
built-in full-text indexes.

Each local phone value compares the median of three runs before the changes
with the median of three after. The second pair reversed the run order. KiB
measures the whole page transfer. Live scores and the revised local desktop
scores use one run each. Lighthouse ran with
`--only-categories=performance,accessibility,seo,best-practices` and either
the default phone settings or `--preset=desktop`. Nine of the 63 local runs
flagged a slower CPU. Small score differences may reflect that variation.

| Path | Live score, phone / desktop | Local phone score | Local phone KiB | Local phone LCP (s) | Local desktop score |
| --- | ---: | ---: | ---: | ---: | ---: |
| `/` | 96 / 100 | 96 → 97 | 213 → 178 | 1.50 → 0.83 | 100 |
| `/topics` | 100 / 100 | 98 → 99 | 269 → 190 | 0.60 → 0.66 | 100 |
| `/meetings` | 94 / 96 | 92 → 94 | 250 → 187 | 0.60 → 0.60 | 100 |
| `/meetings?q=Council` | 100 / 100 | 93 → 97 | 283 → 195 | 0.60 → 0.60 | 100 |
| `/topics/1037` | 90 / 100 | 91 → 94 | 211 → 177 | 1.83 → 1.69 | 100 |
| `/meetings/545` | 96 / 100 | 91 → 96 | 251 → 218 | 0.61 → 1.50 | 100 |
| `/committees/city-council` | 98 / 100 | 97 → 96 | 239 → 206 | 0.60 → 0.61 | 100 |
| `/members/7` | 95 / 100 | 93 → 94 | 216 → 182 | 0.60 → 0.60 | 100 |
| `/members/7/record` | 98 / 100 | 97 → 98 | 208 → 174 | 0.60 → 0.60 | 100 |

The revised pages scored 100 for automated accessibility, best practices and
SEO in all 36 runs. The desktop Meetings list went from 0.116 to 0.001 CLS
in the local comparison. The member overview went from 0.077 to 0.003 on phones.
City Council lost one performance point while its LCP changed by a hundredth of a
second. Keeping the page's controls and content took priority over that point.
The detailed member record still took about 1.2 s to respond locally and
0.62–0.66 s on the live site. Its source checks remain intact.

On the meeting detail page, Lighthouse switched its largest element from the
opening paragraph to the illustration. A second check used Chromium Element
Timing to compare the same elements in three loads per version at 412 × 823 px,
150 ms latency, 200 KiB/s and 4× CPU slowdown. The paragraph appeared at median
1.16 s before and 1.19 s after. The picture appeared at 2.03 s before and 1.22 s
after. Both versions displayed the same 54,824-byte WebP at 380 × 180 CSS pixels.

Chromium scrolled through every card. For 14 Topics images the encoded response bodies
totaled 103,568 bytes before, then 12,286 / 37,452 / 103,568 bytes at 1× / 2× / 3×.
For seven Meetings images those totals were 64,982 before, then 6,246 / 21,754 /
64,982 bytes. Each card fetched one file at each density. With font requests delayed
550 ms, desktop Meetings CLS fell from 0.111 to under 0.001. Holding the photo on
`/members/7` at 390 px moved the record navigation 41 px before and 0 px after.
An unusually tall photo on `/members/12` still moved it 35 px, down from 78 px.

For each path a Rails integration session warmed up once and timed five GETs.
The table shows median in-process response time and uncached SQL statements from
`sql.active_record`, excluding schema and transaction events. Host load varies.

| Meetings request | Queries before → after | Median ms before → after |
| --- | ---: | ---: |
| Browse | 178 → 12 | 291 → 104 |
| Council | 1,065 → 21 | 2,204 → 254 |
| Council, page 2 | 1,013 → 21 | 2,127 → 245 |
| water | 645 → 21 | 1,426 → 189 |
| Library | 618 → 21 | 1,356 → 156 |
| November 2026 | 442 → 22 | 960 → 111 |
| 2025 | 916 → 22 | 1,741 → 220 |
| No matches | 22 → 5 | 83 → 12 |

Before and after, eight requests matched on normalized visible text, ordered links,
dates and image descriptions. They covered browse, two Council pages, water, Library,
November 2026, 2025 and no results. At 320, 390 and 1350 px Chromium displayed
30 distinct cards across two results pages, opened a result, toggled Share, appended
topics via Turbo, opened a member's sources and browsed recorded votes without
horizontal page overflow. The 390 px check used 150 ms latency and 4× CPU slowdown.

## Verification

Ruby 4.0.10, Rails 8.1.4.1, PostgreSQL 18.7. Local tests ran serially with
`PARALLEL_WORKERS=1` and a disposable schema-only test database.
The 20 changed runtime and test files had SHA-256
`d1fb9f38e0f9064019d335a011b189d94219e6a9a6f2e1fc3676971669a5bba9`
over sorted repository path, NUL, content and NUL. The final portrait CSS
was included in the browser tests and local asset build.

| Check | Result |
| --- | --- |
| `bin/rails test` | 2,835 tests, 22,073 assertions, no failures or errors. The existing PromptRun source association test skipped for a missing meeting fixture, confirmed with `bin/rails test test/models/prompt_run_test.rb -i /polymorphic_source_association/ --verbose`. |
| `bin/rails test:system` | 63 Chromium tests, 1,709 assertions, no failures, errors or skips |
| `bin/rubocop --cache false` | 1,027 files, no offenses |
| `RAILS_ENV=production SECRET_KEY_BASE_DUMMY=1 bin/rails assets:precompile` | Isolated local build passed. Verified both entry points and controller assets in the manifest. |
| `git diff --check` and Markdown link check | Clean diff and 261 local links resolved, including 6 anchors |

The [delivery test](../../test/integration/generated_image_delivery_test.rb) simulated
only provider responses and enabled the image feature locally. It ran the topic refresh
and meeting generator twice per source, replaced a packet illustration with a minutes
illustration, decoded all three responses, checked dimensions and color, and verified
the original bytes and Open Graph links. The [browser check](../../test/system/resident_navigation_journeys_test.rb)
used resource timing and a same-document Turbo visit to Share.

In a separate checkout, five focused tests passed with 88 assertions and the browser
test passed with 10. Substituting an 800 px file for the 264 px file failed both
delivery cases. Cropping the uploaded map lost its top edge. Reintroducing per-item
queries raised the counted search queries to 41 against a limit below 15. Lowering
the footer heading failed its structure check. Preloading all controllers exposed
admin scripts in the browser assertion. Each fault was removed and both groups
passed again. No paid generation, production changes or deployment were performed.
