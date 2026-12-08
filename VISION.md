# VISION.md — Pour Paint

## December 7, 2026 completion review

PR1 and the approved icon PR2 are merged. This pass preserves the target-band
puzzle, all 50 targets, and exact icon artwork. The supply rack is now sorted
before seeded shuffling so its order is stable across processes.

The completion branch adds interrupted-level recovery with undo history, safer
consumable delivery with a durable transaction-ID ledger, live refund handling,
unfinished purchase recovery, visible store outcomes, protected ad callbacks,
correct first-three-win ad exemption, direct Next/Levels routing, adaptive
controls, resize recovery, numbered paint bands, VoiceOver controls, Reduce
Motion and in-game sound settings. Wrong-band hints now explain the required undo.
Remove Ads owners receive optional ad help without viewing an ad; it still caps
stars at one. All levels and free undo remain available without purchase.

Native run 48035040471 (December 8, source `40b0ad7`, production source identical
to `3e776f3`) passed the production engine suite and all 11 SpriteKit checks.
Codex and Muse independently inspected the first/last-level screenshots; the
initial gray-screen renderer defect is resolved. The run then failed before
XCTest because the temporary target generator had a Python keyword collision.
The two-line `abafee4` correction is reviewed and locally exercised. Baseline native
run 48043314945 at `6ea3cba` passed the full engine suite, 11 scene checks and real
XCTest touch journey (67.652 seconds, zero failures). Production app source stays
`3e776f3`. Actual pour/win/returned-to-levels attachments were inspected.

Final run 48051252757 at `23fb621` verifies production app `8dd44d7`, including
the six-line white Levels-title correction. All engine checks, 11 scene checks
and the actual 86.925-second touch journey pass with zero failures. The final
returned-to-levels screenshot confirms the readable white title. Execution was
on standard macos-15-intel; the built app contains x86_64 and arm64 slices.
Final-source ARM execution is not claimed. The preceding ARM job could not
acquire a runner and executed no steps; the bounded Intel fallback succeeded.

The native regression executable tests the real engine,
generator and progress store, including all 50 solutions and separate-process
determinism. A Debug-only scene harness exercises the actual animated SpriteKit
queue and captures first/last-level and win screens. A separate XCTest journey
uses actual screen-coordinate taps to exercise Play, Undo, interrupted-level
recovery, win, Next and Levels. These checks do not establish StoreKit purchases,
ad SDK callbacks, VoiceOver operation or physical-device acceptance.

Visual completion is separate. Muse recovered a richer September 29 gameplay
concept, then corrected its approval claim when asked for the original quote:
there is no recorded Henry approval of that gameplay mockup. The approved rev-2
icon is preserved. The current tubes/paint are functional but simpler than that
glossy card/beaker/star-field proposal. The observed black-on-purple Levels title
is now fixed and verified in the final screenshot. Henry's visual-direction choice is pending;
do not present passing native tests as finished visual or release acceptance.

Release remains separate: release AdMob IDs are placeholders. App Store Connect
products, signing, financial agreements and final archive privacy reports require
live verification; absence of local evidence does not establish their account status.
The historical Catalyst branch is preserved and is not a test of this new code.

Known design limitation: undo refunds the pour counter, so an unassisted solved
canvas always uses par pours and the nominal two-star tier is unreachable. Extra
pours do not remove incorrect bands or increase canvas capacity. This completion
pass preserves those rules rather than silently changing puzzle/scoring design.

## Vision

Pour Paint is a calm, tactile pouring puzzle: study a target artwork, then
recreate its color bands one pour at a time. No timers, no fail states — the
satisfaction comes from planning the pour order and watching glossy paint land
exactly where you meant it to. A 2-minute level that leaves your brain quieter
than it found it.

## Philosophy

- **Free tier is the whole game.** All 50 levels are fully playable without
  paying anything. Monetization (ads, boosters, remove-ads) buys convenience,
  never access.
- **Help first, convert second.** Ads never interrupt a level; the rewarded
  placements (+2 pours, reveal next band) exist to rescue a stuck player, not
  to farm impressions. Interstitials only at level transitions, paced and
  skippable by purchase.
- **Local progress and minimal data collection.** Progress lives in UserDefaults.
  Google Mobile Ads is the third-party SDK. The app's privacy declarations are
  not proof of SDK network behavior; final privacy answers require archive and
  runtime verification. No analytics SDKs, no external billing, no web
  links, no http:// URLs — ever.
- **Juice is the product.** Glossy tubes, liquid streams, splash particles,
  wobble, confetti, synthesized SFX, haptics. Every interaction should feel
  physical.

## Pricing

| Item | Type | Price | Product ID |
|---|---|---|---|
| Remove Ads | Non-consumable | $4.99 | `app.pourpaint.game.removeads` |
| Extra Pours 10-pack | Consumable | $0.99 | `app.pourpaint.game.boosters.extrapours10` |

Each Extra Pours refill adds +2 pours to the current level. Rewarded ads grant
+2 pours or a "reveal next band" hint for free. StoreKit 2 only.

## Initial state (2026-09-29, historical)

- Milestone 1 (gameplay) + milestone 2 (monetization) built in one pass:
  50 certified-solvable levels, full game loop, ads + IAP wired, settings
  store screen, app icon, privacy manifest, release tooling.
- Code is hand-reviewed for API correctness (GMA 11.x, StoreKit 2, Swift 6
  patterns mirrored from the shipped Tidy Up! codebase). **Not yet compiled**
  — no Swift toolchain on this machine; first compile happens on the macOS
  release runner / Henry's Xcode.
- Local repo at `~/workspace/pour-paint`, committed to `main`.
- GitHub repo `OverlordLoader/pour-paint` **not yet created** (no GitHub auth
  on this machine) — Henry creates it, then the local repo can be pushed.
- Release workflow file staged at `~/workspace/your_files/pourpaint-apple-release.yml`
  for Henry to upload via the GitHub web UI (subagents can't push workflows).
- Still needed from Henry/Hermes: App Store Connect IAP products (table above),
  AdMob account + 1 Rewarded + 1 Interstitial ad unit (paste into the
  `// TODO(Henry)` spots + real App ID into Info.plist), provisioning profile
  for `app.pourpaint.game`, `app-store-release-pourpaint` environment secrets,
  banking/tax forms, app preview video + submission.

## Conventions (for Henry and any AI tool working in this repo)

- **Review branches only. Never merge to the default branch without Henry.**
- **No secrets in code.** API keys, ad unit IDs for release, and signing
  material live in GitHub secrets / Henry's hands, never in the repo.
  Debug builds use Google's official test IDs.
- **One purchase flow per platform.** All purchases go through StoreKit 2.
  No external billing, no web links, no `UIApplication.shared.open`.
- **Rules live in one place.** `Game/Models.swift` is the single source of
  truth for pour legality; the generator's certification replays through it.
- **Deterministic everything.** Level N is identical on every device
  (seeded RNG); `tools/gen_pbxproj.py` regenerates the Xcode project
  byte-deterministically — never hand-edit the .pbxproj.
- **Update this file's changelog with every change.**

## Changelog

- 2026-12-08: Completed bounded reliability repairs and independent review;
  final native run 48051252757 passes all engine, scene and real-touch checks.
  White Levels title verified; approved artwork unchanged. Visual direction and
  live provider/device/release acceptance remain open.

- 2026-09-29: Repo created. Initial build: gameplay (certified-solvable
  50-level generator, canvas pouring, undo/hint/restart, star ratings),
  juice (pour streams, particles, SFX, haptics), monetization (AdMob rewarded
  + interstitial, StoreKit 2 Remove Ads + Extra Pours 10-pack, settings
  store), icon set, privacy manifest, release scripts + workflow.


## September 30, 2026 - Independent source verification

Declared the app-scoped UserDefaults required-reason API (CA92.1), based on the app's actual preferences and local save calls. This does not certify App Store privacy answers or third-party SDK behavior. Final signed archive privacy reports and actual-device/network behavior remain release gates.
Fixed unquoted spaced display names in both the Xcode project and its generator.
Added the missing pinned, manually dispatched release workflow with upload off by default and a dedicated release environment. No workflow dispatched.

## October 2, 2026 - Review PR #1 merged

- 2026-10-02: PR #1 "fix: prepare native sources and privacy for launch review" merged to main - Launch review prep: native sources, privacy declarations, and official approved icons. Merge commit acfc2d3236e42d014cf544939ded7529de2d2ba2.
