# Watered
The hydration tracker Apple forgot. Realistic drink textures and playful fluid dynamics make every pour feel alive, with a vision for hydration goals shaped around your climate, health, and training. Private by design. Delightful by nature.

## Current Status

**[Watered 0.8 has passed its release smoke checks](https://github.com/franksedivy/watered-ios/issues/351).** Set three daily reminders on iPhone and choose Apple Health export separately on iPhone and Watch. Each device can export eligible new drinks logged there. On Watch, choose Espresso for 30 ml or turn the Crown to adjust your serving. Imported history never starts an automatic export.

Choose Watch drinks from the 60-drink catalogue on iPhone. After the first settings sync, log offline and catch up through private iCloud when connected. See the [release notes](Docs/releases/0.8-release-notes.md).

## Getting Started
Use Xcode 27.3 with both iOS and watchOS 27.3 SDKs. See [setup](CONTRIBUTING.md#setup) for destinations and sync environments.

Update both apps together on iOS and watchOS 27.0 or later. Older versions can omit drinks with newer device labels.

1. Open `Watered/Watered.xcodeproj` in Xcode.
2. Select the `Watered` scheme to build and run.
3. Use Product > Test to run the test suite.

## Automated Tests
GitHub Actions builds the Watch app and extension and runs unit tests on branch pushes, using a hosted iOS
simulator rather than local simulators. See [Continuous Integration](Docs/Continuous-Integration.md)
for the pinned toolchain, manual runs, test-result artifacts and coverage limits.

Run the [nine UI journeys](Scripts/CI/ui-smoke.txt) locally in Xcode. Report them separately from hosted results.

## Contributing
Changes are managed through pull requests.
- Create a focused branch from `main`.
- Keep each PR scoped to one ticket or a small, coherent change.
- Reference the relevant GitHub issue.
- Summarise what changed and how it was tested.
- Include screenshots or recordings for visible UI changes.
- Review the diff and run relevant tests before merging.
- Keep `main` ready to build and run.

Update documentation alongside behaviour or architecture changes.
## Project Principles
Model-first, small commits, tests, clean separation of concerns.

See the [project principles](Docs/PRINCIPLES.md) for their rationale, product principles and applications of Apple’s design principles.

## Documentation

Repository guidance:
- [Project principles](Docs/PRINCIPLES.md)
- [Agent guidance](AGENTS.md)
- [Contributing](CONTRIBUTING.md)
- [Architecture](Docs/ARCHITECTURE.md)
- [Testing](Docs/TESTING.md) and [Continuous Integration](Docs/Continuous-Integration.md)
- [Releasing](Docs/RELEASING.md)
- [Research](Docs/Research/README.md)
- [Decision-record template](Docs/decisions/TEMPLATE.md) and [handoff template](Docs/handoffs/TEMPLATE.md)

The wiki explains how the app works, with a complete drink reference, calculations and historical decisions. Detailed research, implementation guidance, development workflow and recorded verification live in the repository.

- [Watch app & Widgets](https://github.com/franksedivy/watered-ios/wiki/Watch-app-%26-Widgets)
- [Analytics & Privacy](https://github.com/franksedivy/watered-ios/wiki/Analytics-And-Privacy)
- [Architecture Overview](https://github.com/franksedivy/watered-ios/wiki/Architecture-Overview)
- [Decision Log](https://github.com/franksedivy/watered-ios/wiki/Decision-Log)
- [Hydration data](https://github.com/franksedivy/watered-ios/wiki/Hydration-Data)
- [Drink Types & Contributions](https://github.com/franksedivy/watered-ios/wiki/Drink-Types-And-Contributions)
- [Hydration Model](https://github.com/franksedivy/watered-ios/wiki/Hydration-Model)
- [Research](https://github.com/franksedivy/watered-ios/wiki/Research)
- [Testing Approach](https://github.com/franksedivy/watered-ios/wiki/Testing-Approach)

You can also read about the overall progress in my [Design Engineer's diary](https://github.com/franksedivy/watered-ios/wiki/Design-Engineer's-Diary).

## Current Milestones & Releases
- `0.1` [Core-model](https://github.com/franksedivy/watered-ios/milestone/1), [Release notes](https://github.com/franksedivy/watered-ios/releases/tag/0.1_Core-model)
- `0.2` [Basic Today UI](https://github.com/franksedivy/watered-ios/milestone/2), [Release notes](https://github.com/franksedivy/watered-ios/releases/tag/0.2_Today-UI)
- `0.3` [Add Drink Flow](https://github.com/franksedivy/watered-ios/milestone/3), [Release notes](https://github.com/franksedivy/watered-ios/releases/tag/0.3_Add-drink)
- `0.4` [Persistence & Analytics](https://github.com/franksedivy/watered-ios/milestone/4), [Release notes](https://github.com/franksedivy/watered-ios/releases/tag/0.4_Persistence-and-analytics)
- `0.5` [Drink Catalogue & Apple Health](https://github.com/franksedivy/watered-ios/milestone/5) — [release notes](Docs/releases/0.5-release-notes.md)
- `0.6` [iOS Widget](https://github.com/franksedivy/watered-ios/milestone/6) — [internal checkpoint notes](Docs/releases/0.6-release-notes.md)
- `0.7` [Watch App & iCloud sync](https://github.com/franksedivy/watered-ios/milestone/7) — [release notes](Docs/releases/0.7-release-notes.md)
- `0.8` [Reminders & Test Suite Refinement](https://github.com/franksedivy/watered-ios/milestone/8) — [release notes](Docs/releases/0.8-release-notes.md)
- `0.9` [Detailed UI pass](https://github.com/franksedivy/watered-ios/milestone/9)
- `1.0` [Launch](https://github.com/franksedivy/watered-ios/milestone/10)
