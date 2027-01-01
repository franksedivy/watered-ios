# Continuous Integration

## UI coverage through 1.0

No hosted attempt finished all nine journeys. The ten-minute target applies to the local clean run. At `b93380f` all nine passed in 6m 59s. After Health changes, only the two affected journeys ran at `b6fb4fc` (2m 32s including build and startup, 59.778s in XCTest). See [#256](https://github.com/franksedivy/watered-ios/issues/256) and [#228](https://github.com/franksedivy/watered-ios/issues/228). Record fresh results per candidate.

## Runs

The `iOS CI` GitHub Actions workflow runs on every branch push. Same-repository
pull requests show the check associated with their pushed head commit; there is
no separate PR trigger to duplicate the tests. External fork PRs are not
automatically tested upstream by this initial push-only configuration.

After the workflow reaches `main`, manual runs are available under **Actions >
iOS CI > Run workflow**. Choose a branch when starting a manual run. Existing
runs can also be rerun from their Actions page.

A newer run cancels an older run for the same branch. Jobs have a 45-minute limit,
the test step has a 40-minute limit, and individual test timeouts are bounded.

## Test scope

The package resolution step uses Watered’s `LIQUIDO_DEPLOY_KEY` Actions secret
and a read-only deploy key on LiquidO. A temporary Git configuration redirects
the LiquidO HTTPS URL to SSH for that step. The runner removes the key before
building. Both builds share the checkout pinned in `Package.resolved`.
When rotating the key, install a new read-only public key on LiquidO, replace
the Watered secret, verify a fresh run and revoke the previous deploy key.

CI builds the Watch app and complication, then executes the iOS unit target
with `-only-testing:WateredTests`. The shared plan keeps UI tests available for
contributor-led local runs. Review Xcode Cloud after 1.0. A green hosted run
leaves UI behaviour and physical-device integration unverified.

## Environment

- GitHub-hosted `xcode-27` arm64 image, generally available.
- Xcode `27.3`, selected through `DEVELOPER_DIR` (published inventory identifies build `27C47` as RC).
- One available iPhone Air running iOS `27.0`.
- Shared `Watered` scheme and `Watered.xctestplan`, including its intentional exclusions.
- Simulator tests without distribution signing, provisioning or personal Apple credentials.

The helper checks the pinned Xcode, SDK and simulator before testing. Missing
tooling fails explicitly rather than silently switching toolchains or runtimes.
The application's minimum deployment target is unchanged.

The test entry point refuses local and self-hosted execution. It must not be used
to start tests on a developer's Mac. Its headless helper checks use stub Apple
commands and can safely run locally:

```sh
bash Scripts/CI/test-run-ios-tests.sh
```

UI tests use the existing isolated-storage launch arguments and synthetic data.
CI does not inspect personal drink stores or write to personal Health data.
Physical-device behaviour and visual review remain separate checks.

## Xcode 27.3 migration (#237)

Inventory checked on 17 December 2026: the published `xcode-27` image
`20261216.0451.1` lists Xcode 27.3 RC (`27C47`) at
`/Applications/Xcode_27.3_Release_Candidate.app`, with the 27.3 iOS and watchOS
SDKs. Its simulator inventory lists 27.0 and 27.2, but no 27.3 runtimes.
SDK availability alone does not establish runtime availability.

CI now selects Xcode 27.3 while retaining the available iOS 27.0 runtime.
The Watch scheme and embedded complication extension receive a separate unsigned Debug build. A 27.3 SDK build with an older runtime must be reported separately
from 27.3 flow checks. When changing the toolchain pin, update the helper fixtures
and workflow assertions together, run the headless checks, and verify a hosted
unit run. Build the `Watered` and `WateredWatch` schemes and their embedded
extensions; retain minimum deployment versions of 27.0.

At the initial inventory check, the development Mac had Xcode 27.2 (`27B52`).
Xcode 27.3 and both 27.3 runtimes were subsequently installed; see the
[simulator record](review/237/simulator-flow-checks.md).
No 27.3 build, hosted unit result or device acceptance is established by this
inventory check.

## Results

Open the workflow run from the PR check or repository Actions page. The
`ios-tests-<run-id>-<attempt>` artifact contains toolchain/simulator diagnostics,
the build/test log and `Watered.xcresult` when Xcode produced a result bundle.
Download and unzip it, then open the result bundle in a compatible Xcode to inspect
individual failures, screenshots and any UI-test recordings.

Artifacts are uploaded after successful or failed steps and retained for seven
days. An early infrastructure failure may have logs but no Xcode result bundle.
Cancellation or a hard job termination can prevent upload; GitHub's run logs
remain the first place to check those failures.

The repository is public and uses a standard runner, not a larger runner.
Standard hosted compute is free under GitHub's public-repository policy. Keep
retention bounded and review Actions usage if repository visibility or runner
selection changes. This workflow does not change billing settings.

## Maintenance

Update the runner label, Xcode path/version and simulator pin together after
checking the published runner inventory. Re-run the helper checks and verify a
remote test run. The checkout and upload actions are pinned to full release
commit SHAs; update the SHA and release comment together when reviewing upgrades.

The workflow uses read-only repository contents permission and does not persist
checkout credentials. It does not use privileged PR triggers, distribution
secrets, deployment or automatic merging. Making its check mandatory requires
a separate reviewed branch-protection change.

Before closing the setup ticket, verify a successful remote run and an isolated
intentional test failure, including result retention and the failing check.
Do not merge a failure-probe test into the application.

## References

- [Hosted runner inventory](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)
- [Preview image notice](https://github.com/actions/runner-images/issues/14404)
- [GitHub-hosted runner usage](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)

### Hosted verification — 17 December 2026

[Run 50141679340](https://github.com/franksedivy/watered-ios/actions/runs/50141679340)
passed at `8faa1cf50614e418e4e548014aa6c7809601cfaa`: Xcode 27.3 (`27C47`),
iOS/watchOS Simulator SDKs 27.3, unsigned Debug builds. `Watered`,
`WateredWidget` and `WateredWatch` built; 461 unit tests in 66 suites passed
on iPhone Air / iOS 27.0. UI tests did not execute. Local helper checks
passed (nine CI checks and four build-number tests).

That initial run started from main `cdbd2df`, whose Watch scheme had no complication
extension dependency; it did not verify the Watch complication extension. No compatibility
source fixes were needed for the targets present here. Minimum app and widget
OS versions remain 27.0. Local 27.3 flow checks and signed-device verification
remain pending; this run does not complete #237.

### Integrated Watch complication verification — 18 December 2026

Main `049945c` (including #217 / PR #235) was integrated into the #237 branch.
[Hosted run 50369902159](https://github.com/franksedivy/watered-ios/actions/runs/50369902159)
passed at `26dee98d5c6858e26579547b0fe25852fb89ff15` with Xcode 27.3
(`27C47`), iOS/watchOS Simulator SDKs 27.3 and unsigned Debug configuration:

- `WateredWatch` and its `WateredWatchWidget` complication extension built successfully.
- `Watered` and `WateredWidget` built; 465 unit tests in 67 suites passed on
  iPhone Air / iOS 27.0. UI tests did not execute.
- Nine headless CI helper checks and four build-number tests passed locally.
- App and extension minimum deployment versions remain 27.0; no compatibility
  source changes were needed.

This supersedes the missing-complication build gap in the initial run above.
Local iOS/watchOS 27.3 flow checks, watch-face navigation and signed-device
verification remain pending. The hosted unit result does not complete #237.
The subsequent verification-notes commit changes documentation only.

Subsequent [physical checks and the accepted UI-phase deferral](review/237/physical-device-checks.md) supersede the pending-flow status above.
