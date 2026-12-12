## 2026-12-09 — Package B layout fix (four defects from the coordinator's pixel review of CI run 48306135575)

- **Side panel overflow (regression):** the new Artist row added ~30pt, pushing
  Gallery to a sliver and Blobbi below the fold on fresh levels. The Artist
  row is removed from the side panel entirely — Artist level stays on the
  Stats screen and in the win-overlay lines (`settleWin`). No Package B
  system changed.
- **Coins row truncated:** reverted to the Package A wording
  ("Hint 15 · +2 20"). Allowances now ride as small circular badges on the
  buttons instead: Hint shows hintsRemaining (hidden at 0, button stays
  tappable for the refill offer); +2 shows the owned-refill count, or the
  per-attempt allowance when none is owned.
- **Challenge hearts overlapped "YOUR CANVAS":** the hearts line is removed
  from the GameView HUD (back to title + bands/pours/par). Hearts + the
  hard-limit pours now show in the quest card's status line on challenge
  levels ("♥♥♥ 3 hearts · 0/6 pours (hard limit)"), replacing the idle tip
  / challenge tip line — no new line, no added height.
  `testPackageBScreens` now asserts the hearts at the quest-card location.
- **Blank level-50 capture:** the gameplay-level captures (`[0, 46, 49]`)
  now retry until the file is >100KB, up to 3 attempts with a 5s wait
  (same pattern as `capture_settled`, extended to the loop).

## 2026-12-09 — Retention layer, Package B (MATCH 7–12)

- **Level kinds (MATCH 7–8):** challenge levels 15, 30, 45 (every 15);
  Masterpiece levels 10, 20, 40, 50 (end of each 10-level set). Level 30
  is BOTH: challenge rules + Masterpiece rewards + completes Gallery
  set 3. Level cells carry flame (challenge, orange) and crown
  (Masterpiece, gold) badges, level 30 both, on locked cells too.
- **Challenge levels (MATCH 7):** the pour limit is a hard cap (in
  addition to canvas room); running out without winning fails the
  attempt — input locks, a fail sheet offers a free Retry or Leave.
  Hearts live ONLY here: 3 max, 1 refills per 30 minutes, a rewarded ad
  grants +1. Entering a challenge level needs ≥1 heart (alert on the
  level grid and in game). A fail costs 1 heart and resets the win
  streak; Retry costs no extra heart. Winning a challenge pays a chest
  once per level (50 coins + first unowned cosmetic, or +25 bonus coins
  when the collection is complete). +2 pours are disabled on challenges
  (the canvas is the binding constraint); hints stay enabled.
- **Masterpiece levels (MATCH 8):** winning pays a chest once per level
  (75 coins + first unowned cosmetic, or +25 bonus coins when the
  collection is complete); 3 stars add +25 bonus coins. Level 30 pays
  the challenge chest, not a second Masterpiece chest. Winning a
  Masterpiece (including 30) completes its Gallery set; the Gallery
  sheet groups paintings under set headers ("Set 1 · Levels 1–10",
  etc.) with a completed checkmark.
- **Artist level + XP (MATCH 9):** cumulative XP to reach level L is
  50·L·(L−1) (L2=100, L3=300, L4=600, L5=1000); 100·L XP per level.
  Every level-up pays 20 + 10·newLevel coins once; every 5th level also
  grants the first unowned cosmetic (or +50 coins when the collection
  is complete). The side panel briefly gained one compact Artist row
  (level + XP bar) — removed in the Dec 9 layout fix below, it pushed
  Gallery/Blobbi below the fold; the stats screen shows the full
  breakdown.
- **Win streak + stats screen (MATCH 10):** streak = consecutive wins
  since the last challenge loss (normal levels cannot be lost, so only
  a challenge loss breaks it); best pours per ladder level tracked.
  One settlement entry point, `settleWin`, returns coins + display
  lines (coins, streak, chest, level-up) for the win overlay. New
  Artist Stats screen (home shortcut + Levels entry): Artist level +
  XP bar, current/best win streak, total stars, best daily streak,
  total wins, lifetime coins, endless streaks, best pours per level.
- **Stuck detection (MATCH 11):** the side panel says immediately when
  a wrong band is buried ("Band N doesn't match — Undo to fix it.") or
  the canvas is full ("Canvas full — Undo or Restart."), in orange.
  Stuck means "must undo", never "must pay" — undo is free and
  unlimited. On challenge levels the fail state pre-empts the banner.
- **Booster allowances (MATCH 12):** 2 hints and 1 +2 per level attempt,
  in memory, reset on restart. Using a hint/+2 consumes 1 allowance in
  addition to the existing payment (coins or ad); at 0 the button offers
  a rewarded-video refill (+1, free, optional) — Undo/Restart are always
  free. The remaining allowances were first shown in the coins row
  ("Hint 15 (2 left) · +2 20 (1 left)") — reverted in the Dec 9 layout
  fix above, it truncated; allowances now ride as badges on the Hint
  and +2 buttons.
- **Layout:** the supply tray now goes to two rows at 6+ supplies (was
  7+), so 6 supplies sit in two rows of three per the design review's
  advanced layout. Level 47 (6 supplies) is the screenshot proof.
- No new star paths: totalStars is still 150 after all Package B flows;
  stars are still granted only by PaintEngine ladder wins.

## 2026-12-08 — Retention layer, Package A (MATCH 1–6)

- **Daily Painting (MATCH 1):** one new painting a day, same for everyone —
  UTC date-seeded deterministic level (`DailyPuzzle`, `generateDaily`), streak
  tracked with milestone payouts (3-day +25, 7-day +60, 14-day +120, 30-day
  +250 coins). Entry on home and levels. Daily completions never count
  toward the ladder's stars.
- **7-day reward track (MATCH 2):** visible track, one claim per day
  (10/15/20/25/30/40 coins); day 7 pays a chest (100 coins + a cosmetic, or
  +50 bonus coins when the collection is complete). No buying days; a missed
  day costs nothing.
- **Coins (MATCH 3):** one spendable currency, earned only by playing — level
  wins by stars (10/15/20), daily completion (+20), streak milestones, track
  days, chests. Spent on cosmetics and help (hint 15, +2 pours 20). Balance
  shown wherever spending happens. No gems, no second currency.
- **Stars-NEVER-sold (MATCH 4):** stars are earned only by playing and gate
  the meta. Only `PaintEngine` calls `ProgressStore.recordWin`, only on a
  ladder win; enforced in code, in a `test-engine.sh` grep check, and in a
  regression assertion.
- **Cosmetic shop (MATCH 5):** 9 tube styles, 7 backgrounds, 4 paint
  finishes (glossy/matte/glitter/neon) — all buyable with earned coins only,
  switchable anytime, owned state persisted. All previews code-drawn; no
  Batch 1 art assets. Equipped style/finish/background dress the play scene.
- **Endless levels (MATCH 6):** after level 50, seeded generated levels
  continue forever (hardest config, solvable by construction). Tracks best
  endless streak, current streak, total endless stars; endless wins settle
  like normal levels (stars, coins, Artist-XP hook for Package B).
- Persistence: single `pourpaint-retention.json`, written atomically.
  Offline-first, no sign-in, no accounts, no tracking; no StoreKit changes.
- **Landscape (Henry decision Dec 9 00:16):** app is landscape-only.
  Target + beaker + supply rail sit side by side in the play scene; every
  screen (home, levels, game, daily, rewards, shop, endless, settings) is
  re-laid-out in two columns. The gameplay screen carries a real side panel
  during play: quest + pour progress, next unlock, daily streak, coins, and
  the Undo/Hint/+2 Pours/Restart controls. No logic changes — daily seeding,
  coins, streak math, and persistence are untouched.

## 2026-09-30 - Match installed Google Mobile Ads11 presentation labels

Actual native compilation rejected the newer from: labels. Use fromRootViewController: for rewarded and interstitial presentation against the pinned11.x package.

## 2026-09-30 — Unsigned native simulator verification

Added a free public macOS compile/startup workflow, evidence capture, and a shared Xcode scheme where missing. Supports opening the existing game on Henry's MacBook without App Store submission. No paid service, signing or purchase. Build status is reported separately from full gameplay acceptance.

# Changelog

## 2026-09-29 — Initial build (milestone 1 + monetization)

- New game: **Pour Paint** (`app.pourpaint.game`), native SwiftUI + SpriteKit,
  iOS 17+, portrait only.
- Gameplay: replicate the target artwork's color bands by tapping supply tubes
  to pour bands into the canvas tube, within a pour limit. Unlimited undo,
  restart, "reveal next band" hint.
- `PaintLevelGenerator`: 50 seeded, certified-solvable levels — solution
  pour-sequence generated first, target derived from it, certified by replaying
  the solution through the real game rules; discard-and-regenerate on failure.
  Difficulty ramp: bands 3→6, colors 3→8, pour slack 3→2→1.
- Star rating: 3★ within par, 2★ over par, 1★ with hints/extra pours.
- Juice: glossy tubes, animated pour streams, splash particles, wobble,
  confetti, synthesized SFX (SoundManager), haptics — no assets needed.
- Monetization in from day one:
  - Google Mobile Ads via SPM (rewarded: +2 pours / reveal next band;
    interstitial at most every 3rd win, never mid-level, never first 3 wins;
    test IDs in DEBUG, `// TODO(Henry)` real IDs for release).
  - StoreKit 2: `app.pourpaint.game.removeads` ($4.99, non-consumable),
    `app.pourpaint.game.boosters.extrapours10` ($0.99, consumable 10-pack,
    each refill +2 pours). Verification, `Transaction.finish()`,
    `Transaction.updates`, `AppStore.sync()` restore, refund revocation.
  - Settings screen: Remove Ads row (live price → "Owned"), Extra Pours row
    (price + owned count), Restore Purchases. No dead buttons.
- Privacy: `PrivacyInfo.xcprivacy` declares Device ID for third-party
  advertising (tracking=false, no IDFA).
- Release tooling: `tools/gen_pbxproj.py` (deterministic .xcodeproj with GMA
  SPM wiring + Resources phase for privacy manifest and asset catalog),
  `scripts/generate_icons.py` (9-icon set), `scripts/apple-release-check.py`
  (safety gates), `scripts/apple-release.py` (macOS sign + validate + upload).
  Release workflow saved to `~/workspace/your_files/pourpaint-apple-release.yml`
  for Henry to upload (uses the dedicated `app-store-release-pourpaint`
  environment).


## September 30, 2026 - Independent source verification

Declared the app-scoped UserDefaults required-reason API (CA92.1), based on the app's actual preferences and local save calls. This does not certify App Store privacy answers or third-party SDK behavior. Final signed archive privacy reports and actual-device/network behavior remain release gates.
Fixed unquoted spaced display names in both the Xcode project and its generator.
Added the missing pinned, manually dispatched release workflow with upload off by default and a dedicated release environment. No workflow dispatched.
