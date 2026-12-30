<img align="right" width="72" alt="" src="./justnoiseradio/Assets.xcassets/JustNoiseB3.appiconset/B3.png">

# JustNoise for iPhone

Choose the apps you want to pause. Tap your iPhone on a physical Zap to block them, then tap again to bring them back.

## Latest iOS build · 1.1.3 (82)

**[Download the source ZIP][zip]** · [Build 82 snapshot][source] · [All version tags][tags]

`main` includes the six-screen onboarding and Echo from TestFlight build 82. If you already have the repository, switch to `main` and pull the latest changes.

**On iPhone** — Invited testers can open TestFlight, select JustNoise and look for **1.1.3 (82)**. Updating keeps your existing onboarding progress.

**In Xcode** — Open `justnoise.xcodeproj` from the repository root, choose the `justnoiseradio` scheme and select an iPhone running iOS 18 or later. Use a physical iPhone for Screen Time and NFC checks. See [archive and verification instructions][checks].

## Review the new onboarding

On a fresh install, enter **5 hours**. Each dot represents one month across 70 years. The top third dims for sleep, then the red dots show phone time. In the example of going from 5 hours to 3, 70 dots turn green. That’s nearly six years back.

| What to review | Where to look |
| --- | --- |
| Six screens, copy and buttons | [Onboarding story][story] |
| Sleep timing and monthly estimates | [Timing and calculations][timing] |
| Background grain and rotating illustrations | [Background][grain] · [Illustrations][illustrations] |
| Meet Zap and the physical device | [3D artwork][art] · [Pairing][pair] |
| Echo during a focus session | [How to open and test Echo][echo] |

[source]: https://github.com/tschoni3/iOSJustnoiseApp/tree/ios-1.1.3-82
[zip]: https://github.com/tschoni3/iOSJustnoiseApp/archive/refs/heads/main.zip
[tags]: https://github.com/tschoni3/iOSJustnoiseApp/tags
[checks]: ./docs/RELEASE_VERIFICATION.md
[story]: ./justnoiseradio/Features/Onboarding/OnboardingStory.swift
[timing]: ./justnoiseradio/Features/Onboarding/StoryProgress.swift
[grain]: ./justnoiseradio/Features/Onboarding/StoryAtmosphere.swift
[illustrations]: ./justnoiseradio/Features/Onboarding/StoryIllustrations.swift
[art]: ./justnoiseradio/Features/Onboarding/OnboardingZapArtwork.swift
[pair]: ./justnoiseradio/Features/Onboarding/NFCActivationView.swift
[echo]: ./docs/IOS_ECHO.md
