# Welcome to Justnoise

This 16-second, silent portrait film follows Zap confirmation for people who still need to sign in on iOS. It shows everyday moments people could spend away from their phones. The first shot carries the light of the confirmation into a new day. All seven changes of scene use straight cuts, including the cut from the hammock back to sunrise when the film loops.

The onboarding wordmark stays centered above the film as Zap confirmation gives way to sign-in. The app draws it separately so it stays in place over both the video and the still. The welcome heading already names the app, so VoiceOver skips the decorative wordmark on this screen.

## Credits and edit

Each clip came from Pexels under the [Pexels License](https://www.pexels.com/license/). The people in the film illustrate everyday activities and do not endorse JustNoise. Edit starts refer to the first frame of each shot. Source in-points are in seconds before the listed frame trims. Shots 54 and 51 play at their original speed, converted from 29.97 and 25 fps to 24 fps respectively. The other five shots keep their existing frame timing.

| Edit start | Clip | Moment | Source and creator | Source in | Frames |
| --- | --- | --- | --- | ---: | ---: |
| 0.00 | 03 | Arms wide at sunrise | [Matthias Groeneveld](https://www.pexels.com/video/silhouette-of-a-man-walking-on-the-beach-at-sunrise-14458146/) | 12.46 | 41 after trimming the first 12 |
| 1.71 | 11 | Coffee on the rooftop | [Dario Fernandez Ruz](https://www.pexels.com/video/woman-drinking-her-morning-coffee-6877261/) | 4.30 | 50 after trimming the first 9 |
| 3.79 | 54 | Café desk | [Pavel Danilyuk](https://www.pexels.com/video/a-man-typing-on-his-computer-in-the-cafe-4318511/) | 4.45 | 48 after trimming the first 5 |
| 5.79 | 22 | A run in the sun | [pedro furtado](https://www.pexels.com/video/active-woman-jogging-outdoors-in-daylight-38132685/) | 1.64 | 55 |
| 8.08 | 25 | Shaping clay | [KoolShooters](https://www.pexels.com/video/close-up-video-of-a-person-molding-a-clay-9733096/) | 3.40 | 58 |
| 10.50 | 51 | Picnic hug | [Kampus Production](https://www.pexels.com/video/family-having-a-picnic-at-the-park-6300679/) | 2.20 | 67 |
| 13.29 | 36 | A hammock by the sea | [Peggy Anke](https://www.pexels.com/video/person-relaxing-hammock-6628132/) | 2.56 | 65 |

## App assets

Clip numbers refer to the Pexels galleries for builds 115, 119 and 121. The café scene runs from frame 91 through 138 between coffee and the run. The picnic runs from frame 252 through 318. The hug sits just to the right of the wordmark. The beach, coffee, café and picnic clips are landscape sources, cropped to keep the action above the controls. The rooftop and café sources are 1280 × 720, so these crops have less detail. All color and framing adjustments are baked into the export.

Only `WelcomeMoments.mp4` and `WelcomeMoments.jpg` in `justnoiseradio/Features/Auth` ship with the welcome screen. The video is 1080 × 1920, 24 fps, 384 frames, SDR BT.709, HEVC Main with an hvc1 tag. It has no audio track. The JPEG comes from frame zero of the final encode.

The player runs locally while the welcome screen is active. The still covers the handoff and remains visible with Reduce Motion, VoiceOver, Low Power Mode or a playback failure. Sign-in remains interactive without waiting for video.

When replacing the edit, verify the opening frame, the loop point and face placement at both compact and standard sizes. Run AccountPresentationTests and the review-only ZapHandoffTests. Keep the unedited source clips and preview exports outside the iOS target.
