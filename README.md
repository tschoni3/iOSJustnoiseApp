<img align="right" width="72" alt="" src="./justnoiseradio/Assets.xcassets/JustNoiseB3.appiconset/B3.png">

# JustNoise for iPhone

Choose the apps you want to pause. Tap your iPhone on a physical Zap to block them, then tap again to bring them back.

## iOS 1.1.3 (127)

**[Download the source ZIP][zip]** · [Build 82 snapshot][source] · [All version tags][tags]

This branch contains the source for build 127 with Shuffle and Echo. Open a saved mode to manage its schedules. After three qualifying sessions at a similar time, JustNoise can suggest a repeat. You choose the days and confirm the first start.

**Upgrading from 1.1.2** — Set up your modes and schedules again. Earlier versions stored them on the phone without an account owner. The old settings stay private and inactive. Your Zap stays paired. Existing account-specific settings are preserved.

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
[zip]: https://github.com/tschoni3/iOSJustnoiseApp/archive/refs/heads/codex/ios-1.1.3-127.zip
[tags]: https://github.com/tschoni3/iOSJustnoiseApp/tags
[checks]: ./docs/RELEASE_VERIFICATION.md
[story]: ./justnoiseradio/Features/Onboarding/OnboardingStory.swift
[timing]: ./justnoiseradio/Features/Onboarding/StoryProgress.swift
[grain]: ./justnoiseradio/Features/Onboarding/StoryAtmosphere.swift
[illustrations]: ./justnoiseradio/Features/Onboarding/StoryIllustrations.swift
[art]: ./justnoiseradio/Features/Onboarding/OnboardingZapArtwork.swift
[pair]: ./justnoiseradio/Features/Onboarding/NFCActivationView.swift
[echo]: ./docs/IOS_ECHO.md
