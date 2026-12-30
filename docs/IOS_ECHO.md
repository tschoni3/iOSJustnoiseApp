# Shuffle with Echo on iOS

Echo is available during an active Zap while signed in with Screen Time access.
Debug and Release both enable it with `JUSTNOISE_ECHO=YES`. Turning Echo off
disables both ways to open the deck. There is no notebook route. Android and
the Echo v1 server API are unchanged.

## Discover Echo

Rub the Zap left and right on the active session screen. The disc flips on
the same vertical axis as the Home mode carousel. Both directions count,
and the selected mode stays fixed. Fine movements turn the disc. Faster
rubbing increases the glow and vibration. Slowing down softens both and
allows the charge to fall. Brief reversals retain charge. Pausing lets the
extra glow fade over 0.75 seconds. Only sustained rubbing inside the disc
opens Echo. Vibration stops on release.

Release a moving disc and it continues in the last direction. A faster
flick coasts longer, regardless of the angle at release. The spin eases
to rest with the front upright. A new drag takes over at the visible angle.
Coasting and dragging past the rim add no charge. Reduce Motion keeps the
disc still. Taps and long presses keep their usual actions. The **Discover
Echo** accessibility action opens the same deck without rubbing.

Waiting or returning to the app never reveals Echo automatically. Reopening
Echo during the same Zap resumes an unfinished round. A completed round stays
retired for the rest of that Zap, even after an app restart.

## Card deck

The red Justnoise deck shuffles on entry. Tap the figure or Shuffle to mix
again. Drag the top card, tap the stack or use Draw a card. Reduce Motion
settles the deck immediately. Opening and shuffling do not consume an event.
Opening Gems or leaving Echo cancels any draw still waiting for the shuffle.

The 20 public events in `product/behavior/echo-ios/contract.v1.json` rotate
without replacement across Zaps. The six visible backs animate independently.
There are at most two reveals per Zap. A redraw explicitly discards the first
card and any edits. The next cycle starts with a different card. A local
account-scoped file records the remaining IDs, last ID, a one-way marker for
one Zap, reveal count and current draw ID. Account cleanup removes this file.
Reopening resumes the face. Unsaved words, ink and reactions stay in memory.

Four Play along cards can ask for one short ending. Each request uses a fresh
v1 context with the public card, the submitted pick and the local language
instruction. AI requires explicit approval. Revocation is available in the
avatar menu on the face. A parked draft needs separate approval. No recording,
sketch, other card or saved Gem accompanies the request. Offline endings are
local. The other 16 events need no provider. Add words, sketch, react or keep
the unmodified card directly on the same screen.

The microphone is opt-in. The app compares English and German hypotheses for
a take locally if both recognizers are available. An in-memory audio buffer is
released after the take or cancellation. The transcript is editable before
sending. Dictated or pasted words remain editable past the 64-character
event limit. Shorten the submission to enable the arrow. The choice applies
to a whole take and does not guarantee accurate
code-switching. No timer or dictation picker is shown in this view.

Save as Gem stores the visible card, submitted words, ending, reaction, side
and optional drawing on this iPhone, then folds the card away and returns to
Zap. Version 3 is used only for collections with event reactions. Versions 1
and 2 remain readable.

## Verification

Run `bash scripts/verify-product-contracts.sh` and `bash scripts/verify-ios.sh`.
Check deck entry, resume and teardown in EchoPresentationTests.

On a physical iPhone, check the following during a signed-in, authorized Zap.

- Wait and switch away and back. The Zap stays visible without an invitation.
- Rub briskly, then slowly, then hold still. Check the glow brightens, dims
  and fades. A gentle stroke alone must never open Echo or start a scan.
- Swipe the same distance at a slow, medium and fast pace in both directions.
  The faster the release, the longer the disc should spin. It should slow
  continuously without a pause, reversal or sudden stop. Grab it midway and
  move it in the opposite direction. Releasing after a pause should not throw it.
- On a supported iPhone, compare the light vibration when swiping modes with
  the stronger effect during a rub. Check that the motor stops on lift,
  interruption, leaving the screen and holding still.
  Check that tapping and holding still work independently.
- Keep rubbing. Verify the edge and back come into view as on idle Home,
  the mode stays selected, haptics intensify and the deck opens once.
  Close the deck and use **Discover Echo** with VoiceOver to resume the same round.
- Finish the round and relaunch during the same Zap. Neither entry opens it again.
  Ending the Zap clears the round.
- Check offline play, AI consent, older Gems, microphone permissions and on-device speech.
