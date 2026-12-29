# Watered agent guidance

Agreed project guidance. Read alongside [Contributing](CONTRIBUTING.md).

## Collaboration

Implement work when Frank asks for implementation. When he says “you guide, I do”, give one small explained action, wait for his result and review it before continuing. Do not scaffold or edit in that mode unless invited. Preserve an explicitly chosen working mode across follow-ups.

Keep explanations plain and proportional to the task. Small comment or copy edits should stay small. Ask only when missing information materially affects scope, correctness or an authorization boundary; continue independent authorized work meanwhile.

## Start and scope

- Read the task and relevant docs, then inspect branch, working tree and affected code. Preserve unrelated changes.
- Define the outcome and observable completion checks. Keep one independently reviewable change per task; a release chat coordinates scope rather than accumulating implementation.
- Use Frank’s usual checkout at `/Users/frank.sedivy/Developer/Repos/BytePie/watered-ios` by default, with a focused branch. Create or use a separate worktree only when Frank explicitly agrees that parallel work requires one; do not create worktrees for routine sequential work.
- For agreed parallel work, identify which folder and branch each person is using, and release any branch held by an agent worktree before handing it back to Frank’s usual checkout. Do not create extra chats or delegate unless requested.
- Treat unrelated improvements as follow-ups. Do not broaden a bug fix into general cleanup.

Investigation default: after roughly 15 minutes, report what evidence has been found and the next hypothesis. After two attempts produce no new evidence, change approach or explain the precise blocker. A useful checkpoint is not a claim that the task is finished.

## Implementation

Use the [project principles](Docs/PRINCIPLES.md) for the reasoning behind these conventions. Follow the model-first approach and existing Swift conventions. Keep calculation, persistence, presentation and view responsibilities distinct; prefer a focused extraction over a speculative framework. Update concise `///` comments when the changed contract needs explanation.

Use `// MARK: - Section Title` to separate distinct responsibilities in longer Swift files, including test suites. Choose short, descriptive titles that make Xcode’s jump bar useful. Match the surrounding indentation and place each marker above the first declaration’s `///` comments and attributes. Keep small, single-purpose files simple and avoid a marker for every method.

For non-obvious Swift contracts, use DocC `/// - Parameter name:` for one argument or `/// - Parameters:` followed by an indented `///   - name:` for each argument. Use local parameter names in declaration order. Explain purpose, units, constraints and callback timing where relevant. Include `/// - Returns:` and `/// - Throws:` when callers need to understand outcomes or failure conditions. Skip redundant descriptions for self-explanatory private helpers.

Preserve these current contracts:

- Logged drinks retain captured catalogue facts; new catalogue content must not rewrite history.
- Unknown estimates remain unknown, distinct from zero or negative values.
- Persistence succeeds before in-memory drink state and success analytics change.
- [Put local actions first](Docs/PRINCIPLES.md#put-local-actions-first) on iPhone and Watch. Never wait for HealthKit, cloud sync, widget or complication publication, notifications, analytics or any other integration to confirm a local save or accept the next action. Run blocking calls off the main actor. A task that inherits main-actor isolation can still block the UI.
- When changing integrations, test with a service that never replies. Verify repeated local saves, navigation and failure recovery while it is stalled. Keep retries independent and idempotent. Unknown creation-time eligibility must never become an export through a later grant.
- Repeating a recent drink creates a new entry under current catalogue rules.
- Profile goal edits commit once on dismissal when changed; display-unit changes do not create goal history.
- Never silently reset a user's database. Development-data deletion requires an explicit user action.
- Debug analytics are local; Release analytics discard events. Optional HealthKit export uses explicit write consent, creation-time eligibility and durable per-type retry/cleanup; it never backfills history automatically.

See [Architecture](Docs/ARCHITECTURE.md) for source pointers, and verify affected contracts against current code.

## Verification and completion

Use [Testing](Docs/TESTING.md) to select checks. Agent-run simulator suites default to hosted CI; do not bypass the CI runner's local-execution guard. Documentation-only edits need link and whitespace checks, not an iOS suite. Add regression tests for meaningful behaviour changes, particularly persistence and calculations.

Report exactly what ran, on which revision/environment, and what remains unverified. Focused green tests are not a full-suite pass; simulator checks are not physical-device review. Do not repeat passed checks without a new change or unresolved concern.

Before a commit, inspect the full diff and explicitly include intended new files. Keep commits focused. Reference the relevant tickets in every commit message, including any related or parent tickets that the change contributes to, for example `Add reviewed tea estimates (#101, #102)`. Create a PR, including a draft PR, only when Frank explicitly requests it; implementation, commit or push requests do not authorize PR creation. A PR should explain the problem, resulting behaviour and verification. Before reporting a PR as created, complete and verify its applicable metadata using the [PR metadata checklist](CONTRIBUTING.md#pr-metadata-checklist): assignee, labels, milestone, project, reviewers and issue links. Inspect relevant and parent tickets for context; report fields that are intentionally inapplicable or blocked by permissions rather than silently leaving them blank. Explicit agreement is required before merging or publishing a release; issue or PR approval does not itself authorize production release.

Before opening a PR after local Xcode verification, check `BuildNumber.txt` and `WatchBuildNumber.txt` against the final verified builds for the platforms built. If the task calls for the final counter to be recorded, include it in the final branch commit and verify it in the PR diff. Temporary scheme settings used for verification stay out of the PR unless they are an agreed project change.

Frank handles merges. Merge only when Frank explicitly says “Go ahead and merge it” for the specific PR. A request to create or prepare a PR, a green check, or release approval does not grant merge permission.

Read the issue’s native GitHub sub-issues and blocking relationships before adding a closing keyword to a PR. If an open item is still part of the issue, leave the parent open and use a reference instead.

Before reporting an issue complete or a closing PR ready, reconcile every acceptance checkbox against recorded evidence. Check satisfied criteria; leave unmet criteria unchecked with an explicit blocker or agreed scope decision. After a merge, verify the issue state, acceptance checklist and relevant parent child-ticket checkbox, then read back the saved changes. A completion comment or automatic issue closure does not replace checklist updates.

Finish with the changed behaviour, checks and result, limitations and any required next action. For unfinished work moving chats, use the [handoff template](Docs/handoffs/TEMPLATE.md). Do not mark incomplete work done because a time budget ended.
