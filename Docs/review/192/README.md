# Widget layout review — #192

29 November 2026, Xcode 27.2 (27B52). Synthetic 2,000 ml goal; contributions
520, 2,300, unknown, zero and −200 ml, plus unavailable data.

These six sheets render the production `WidgetSummaryView` layout with SwiftUI
ImageRenderer on macOS, at 158 × 158, 338 × 158 and 76 × 76 points, 2× scale.
The temporary harness supplied the read-only widget family directly, mapped the
unavailable-on-macOS circular enum case to a stand-in, loaded the existing drop
from its file and rendered the Link's label as a Group because ImageRenderer
cannot render the native Link. Home backgrounds were supplied explicitly;
circular uses a neutral sample backdrop. These adaptations are confined to the
rendering harness, not the app or extension. Native font metrics can differ on iOS.

The sheets establish state hierarchy and basic geometry only. They do **not**
verify actual widget sizes, link hit testing, gallery delivery, tinting/accenting,
privacy redaction, Dynamic Type or VoiceOver. Physical-device and broader iOS
integration evidence remains under #193; #192's corresponding acceptance items
remain open. The approved Figma mockups were visual references, never bundled UI.
The gradient is shaded more strongly than those mockups for white-text contrast.

| Layout | Light | Dark |
| --- | --- | --- |
| Small | [Sheet](small-light.png) | [Sheet](small-dark.png) |
| Medium | [Sheet](medium-light.png) | [Sheet](medium-dark.png) |
| Circular | [Sheet](circular-light.png) | [Sheet](circular-dark.png) |

Local compilation: Debug app/extension build passed; subsequent Debug
`build-for-testing` passed after correcting two mutating-call Swift Testing macro
assertions. No local simulator test suite ran. Hosted execution is recorded in the
issue comment with its exact commit and run URL.
