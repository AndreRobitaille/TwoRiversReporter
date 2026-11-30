# Application indexing and open-mode invitations, November 30, 2026

Base: `ba2de632c7f317ef0eee6e4be677df878a465931` on `master`.
This check covers the application-page cleanup in GitHub issue 214.
It does not change access mode, crawler verification, member pages, or CSP.

## Contract

[DEVELOPMENT_PLAN.md](../DEVELOPMENT_PLAN.md) requires every application
response to send `X-Robots-Tag: noindex, follow`. That includes the new form,
the submitted confirmation, the emailed edit form, a validation-error
re-render, and an invalid or expired link. Open mode removes the application
invitation from the public header, the sign-in page, and the Account page,
and the sign-in page says that reading is public. Gated mode keeps those
invitations and their wording. The presentation uses the existing
`site_gated?` predicate. Existing sign-in, passkeys, settings, and API
credentials stay available. The application URL stays reachable by a direct
link. Application URLs stay out of the sitemap. `robots.txt` does not
disallow them, and its comment no longer says that full reporting always
requires server-side verification.

Affected workflows: [AUTH-01](account-workflows.md#auth-01--request-a-sign-in-email-p0),
[AUTH-06](account-workflows.md#auth-06--start-an-application-and-verify-email-p1),
[AUTH-09](account-workflows.md#auth-09--read-own-account-profile-p1),
and [RES-12](resident-workflows.md#res-12--understand-the-site-and-discover-available-pages-p2).

## Local execution

Environment: Ruby 4.0.7, PostgreSQL 17.11, database
`two_rivers_reporter_test`. Data was synthetic. No production data, mail
delivery, or deploy was used.

`bin/rubocop` on the changed controller and the three changed test files
reported no offenses.

`bin/rails test test/integration/application_indexing_test.rb test/integration/application_layout_auth_state_test.rb test/views/settings_profile_show_test.rb test/controllers/applications_controller_test.rb test/controllers/settings/profile_controller_test.rb`
finished with 59 runs, 507 assertions, 0 failures, 0 errors, 0 skips.
The indexing file includes the rate-limited start, which redirects with
"Try again later." and still sends the header.

## Defect detection

Baseline for the new assertions was the same three files after the header
and invitation code were restored. 27 runs, 195 assertions, 0 failures.

Removing the application `before_action` made
`ApplicationIndexingTest#test_application_pages_send_X-Robots-Tag_noindex_follow`
fail. The new-application response header was nil. The test expected
`noindex, follow`.

Rendering the public Apply link without `site_gated?` made
`ApplicationIndexingTest#test_open_mode_hides_application_invitations_and_still_serves_the_form`
fail. Open mode found 1 `nav.site-nav a` with text Apply. The test expected 0.
The restored header assertion in the same run passed.

Both edits were restored. The same three files then finished with 27 runs,
195 assertions, 0 failures, 0 errors, 0 skips.

## Limits

Browser journeys were not re-run for this record. The invitation and header
checks are HTTP and view renders. A signed-in pending applicant cannot load
Account, so the gated "Start an application" link is covered by the view
test rather than a session request. No production crawl was requested or
performed.

`bin/ci` then passed on this working tree. Setup, application tests
(2789 runs, 21304 assertions, 0 failures, 0 errors, 1 skip), browser
journeys (56 runs, 1593 assertions, 0 failures), RuboCop (1011 files),
bundler-audit, importmap audit, and Brakeman (0 warnings) all passed.
The one skip is `PromptRunTest`, "No meeting fixture available". It is
outside the new indexing tests. Those files reported 0 skips when run
on their own.
