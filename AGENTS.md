# AGENTS.md — TwoRiversReporter

This file is the compact entrypoint for coding agents working in this repository.

## Source of Truth / Precedence
- Product and architecture requirements: `docs/DEVELOPMENT_PLAN.md`
- Topic extraction, governance, and lifecycle rules: `docs/topics/TOPIC_GOVERNANCE.md`
- UI/styling/design-system rules: `docs/plans/2026-03-28-atomic-design-system-spec.md`
- Detailed project handbook: `CLAUDE.md`
- Common operator workflow: `docs/SHARED_HOST_DEPLOYMENT.md`
- Production entry point: `docs/DEPLOYMENT.md`
- Detailed production playbook: `.claude/skills/deploying/SKILL.md`
- Page and transcript-pipeline playbook: `.claude/skills/page-architecture/SKILL.md`

If guidance overlaps, follow the more specialized document.

The `.claude/skills/` files are shared repository playbooks despite their
tool-specific directory name. Non-Claude agents should read them directly
rather than duplicating them into another agent directory.

## Choose Work by Resident Value

For resident-facing work, state in one sentence before adding or expanding a
work item: the resident question it answers, the meaningful action/outcome it
clarifies, and the demonstrated misunderstanding or obstacle it fixes. A missing
field, possible edge case, or sentence in an older design is not sufficient.
Put that sentence in the progress update so scope drift is visible before the
work starts; this is not a new planning document or routine approval step.

- Prioritize what officials promised, meaningful decisions/work, practical effects
  on residents, and issue outcomes. Preserve clear sources and honest coverage gaps.
- Technical work qualifies when needed for that task or a concrete correctness,
  privacy, access, reliability, or spending problem. Name the affected behavior;
  do not invent a hypothetical severe consequence to justify expansion.
- Reuse accepted facts and existing workflows. Correctable reporting errors do
  not require a general records-management system. Routine arrival timestamps,
  procedural minutiae, and exhaustive source completeness are not feature gates.
- If the value cannot be stated concretely, defer the work. Do not add it to an
  issue's acceptance criteria or make it block closure. Preserve useful existing
  work; sunk effort does not make an optional branch a delivery dependency.
- Use available resident reviewers to challenge unclear priorities or substantive
  presentation changes. Their feedback tests usefulness, not source accuracy.
- Verification proves the chosen behavior; it does not choose or enlarge product
  scope. Reuse existing evidence and test the changed boundary proportionately.

Apply diminishing returns to the whole project: development time, architecture,
testing, edge cases, presentation and data completeness, as well as API costs.
Read [AUDIENCE.md](docs/AUDIENCE.md) when planning, building, or reviewing resident-facing features.
For election-specific features, also follow [Developing election-time features](docs/ELECTION_FEATURES.md).

A useful, sourced account of important promises, meaningful work and issue
outcomes is sufficient; it need
not reconstruct everything an official has ever done. Once residents can answer
those questions without being materially misled, stop expanding the feature.
Fix demonstrated problems and disclose material gaps; minor omissions and
optional refinements are not completion blockers.

Current owner direction and the parent issue's bounded acceptance supersede
older proposal details. For council profiles, apply #234 before promoting a
detail from the long design into required implementation work.

## Start of Repository Work

Before starting work, run `git pull --ff-only --no-rebase` and refresh the local
development database from production as Andre has requested. Preserve local changes. For the
database refresh, use the production SSH rule below, exclude production auth and
queue state, scrub user admin and passkey fields in a staging restore, and retain
the prior development database when promoting the verified restore.

## Mandatory Production SSH Rule
Before **any** production SSH operation, including read-only inspection, establish
and verify one persistent SSH tunnel using `.claude/skills/deploying/SKILL.md`.
Reuse it for every SSH, Kamal/Net::SSH, Docker/buildx, and verification command.
This is a prerequisite, not a fallback after connection failures. A control
socket alone does not route Kamal or Docker through it; configure both clients
as the playbook specifies. If the tunnel fails, stop remote work and report the
blocker; do not loop on fresh connections or bypass it with direct SSH.
Keep the tunnel through verification, then close it and remove temporary config.
Follow `docs/SHARED_HOST_DEPLOYMENT.md` for the same operator sequence used by
LegionPostTools and wipost165, and `docs/DEPLOYMENT.md` for Two Rivers details.
Use `bin/release session` for this lifecycle; `bin/release check` is local-only.
Images build on isolated GitHub Actions runners. `bin/publish-image` publishes
a successful exact-revision artifact only when explicitly authorized; deployment
remains manual via `release_deploy` in the existing session. Require the verified
`RELEASE_IMAGE_DIGEST`; never fall back to building on production.
Repository instructions take precedence over older memory recipes that describe
the tunnel as optional. Public HTTPS health checks do not require SSH.

### Deploys
Deploy only when Andre explicitly asks. A merge to master is not a deploy.
Run every Kamal command through the session's `release_kamal` helper
(`trr_kamal` remains a compatibility alias).
After a failure, wait at least 5 minutes before any single further attempt.
Other production data copies require Andre's explicit approval. On a deploy he
asked for, still take the playbook's database dump before a destructive migration.

## Before Changing X, Read Y
- Any behavior change or test review → `docs/application-map/README.md`, `docs/application-map/maintenance-and-qa.md`, affected workflow IDs, and their binding product/specialized requirements
- Topic extraction / triage / summaries / lifecycle → `docs/topics/TOPIC_GOVERNANCE.md`
- UI, CSS, components, themes → `docs/plans/2026-03-28-atomic-design-system-spec.md`
- Meeting/topic behavior or recent feature details → relevant spec in `docs/superpowers/specs/`
- Prompt template or AI pipeline work → `CLAUDE.md`, `.claude/skills/deploying/SKILL.md`
- Homepage / topic show / meeting show / transcript pipeline → `.claude/skills/page-architecture/SKILL.md`
- Sign-in, membership, admin access, or transactional email → `docs/superpowers/specs/2026-07-23-passwordless-auth-and-applications-design.md`
- Session lifetime, persistent sessions, context matching, or step-up reauthentication → `docs/superpowers/specs/2026-07-25-session-and-reauthentication-hardening-design.md`
- Anonymous/public access behavior → `docs/superpowers/specs/2026-07-24-tiered-public-access-design.md`
- Deploy / production operations → `docs/SHARED_HOST_DEPLOYMENT.md`, `docs/DEPLOYMENT.md`, `.claude/skills/deploying/SKILL.md`, `config/deploy.yml`
- Admin navigation, admin styling, or any `/admin` page → `docs/superpowers/specs/2026-07-26-admin-ui-revamp-design.md`

## Local Ruby Gems

Local gems live outside the checkout at
`/home/andre/.local/share/bundle/tworiversreporter`. Before setup, development,
tests, or local CI in a new clone/worktree, follow
[Local Ruby gems](README.md#local-ruby-gems) and configure its ignored
`.bundle/config` to use that permanent directory. This setting is not copied by Git.
Do not recreate `vendor/bundle/`, point persistent development at a `/tmp` bundle,
or delete the external bundle during repository/worktree cleanup. The store is
shared by this application's local checkouts. Preserve the tracked `vendor/fonts/`
assets. Install missing locked gems with `bundle install --jobs 1`; verify the
effective path and development boot before removing any old installation.

## Core Commands
- Setup: `bin/setup --skip-server`
- Dev server: `bin/dev`
- Jobs: `bin/jobs`
- Tests: `bin/rails test`
- Lint: `bin/rubocop`
- Local CI: `bin/ci`

CI note: `bin/ci` runs setup, application tests, browser journeys (`bin/rails test:system`), RuboCop, bundler-audit, importmap audit, and Brakeman. GitHub CI runs application and browser tests against PostgreSQL. Run ordinary and browser suites serially against each test database.

## Verification Rules
- Behavioral verification is required alongside development TDD for every behavior change. Passing implementation tests alone is insufficient; follow `docs/application-map/maintenance-and-qa.md`.
- Derive acceptance from binding requirements and the user task before inspecting implementation/test assumptions. The application map is a derived reference; do not turn observed behavior into a requirement. Resolve conflicting contracts before changing behavior.
- Identify affected workflow IDs and relevant roles, access modes, starting states, failure paths, representations, and downstream transitions. Exercise the complete affected task across the risky boundary: browser for visible controls/Turbo/CSRF/cookies/native credentials, HTTP for authorization and persisted state, deterministic jobs/services for data stages.
- Assert the meaningful outcome, persisted state, and later-request behavior where applicable. Prove allowed content/access before denial checks. Mocks may replace external transport/providers, but must not bypass the boundary being verified; disclose simulated or unverified portions.
- For new or materially changed behavioral assertions, prove representative defect detection in an isolated local test environment: clean passing baseline → one bounded fault → intended assertion fails → restore → rerun to green. Boot/syntax failures do not count. Preserve unique defect detection when simplifying tests.
- Confirm the actual runner discovers and executes the relevant tests; record exact revision/environment, commands, assertions, skips, and limits. Keep implementation coverage, workflow coverage, and demonstrated defect detection separate. Review expectations independently against requirements; implementation/test agreement or another agent's agreement does not prove correctness. Update affected map/evidence entries; report unresolved variants rather than marking them verified.
- Ruby/model/job/service changes: run targeted Minitest files and `bin/rubocop`.
- Multi-stage AI/data changes: compare counts and distinctive content at every major upstream → downstream boundary; polished final output is not proof that data survived.
- Absence/gating tests: first prove the content is present for an allowed user, then remove the guard and confirm the test fails. Test quantity and identity caps separately from canary-text sweeps.
- Ruby syntax-only checks use `ruby -c path.rb`; never use `load` for syntax checking because it executes the file.
- After `bin/rails db:migrate`, run `bin/rubocop -A db/schema.rb` and inspect its diff so schema formatting noise does not hide the real migration.
- Before claiming completion, state which commands and checks actually ran.

Documentation-only changes require link/anchor and consistency checks, not new
application tests. Use verification proportionate to the affected behavior;
production data copying, real email delivery, paid AI calls, and deployment
still require their existing authorizations.

## Repo Rules
- Single Rails app; avoid introducing new services/frameworks.
- Prefer server-rendered HTML; use minimal JavaScript.
- Keep controllers thin; put business/pipeline logic in jobs and services.
- Jobs must be idempotent and safe to re-run.
- AI calls go through `Ai::OpenAiService`.
- Official documents remain authoritative; AI output must not replace source records.
- Gated mode protects generated analysis and aggregation, not the authority or public nature of official records. Withheld content must never be rendered into HTML, metadata, attributes, or alternate response formats.
- Prompt JSON arrays must state explicit cardinality; schema shape alone does not prevent the model from collapsing distinct events. Scope editorial voice to named fields and keep evidence-bearing fields neutral.
- After two rounds of phrase-level prompt fixes for the same failure mode, investigate upstream data, topic governance, or prompt structure instead of extending a banned-phrase list.
- Production prompt-template changes must be deployed before running production `prompt_templates:populate`; the task reads from the running image.
- Do not use emoji in user-facing copy.

## Local Development Gotchas
- Bind servers to `0.0.0.0` because the development machine is accessed remotely. Browser automation that exercises passkeys must use a `localhost` origin because WebAuthn requires a secure context.
- Generated-image blobs are absent in local development. Broken local thumbnails are expected; do not treat them as an image-loading regression.

## More Detail
For architecture, domain models, deployment notes, and workflow caveats, read `CLAUDE.md`.

For application interfaces, roles, workflow transitions, and the behavioral QA
reference, see `docs/application-map/README.md`. The map distinguishes intended
behavior from implementation observations and unresolved verification; binding
product and specialized specifications remain authoritative.
