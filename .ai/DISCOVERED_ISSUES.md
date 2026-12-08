# Pour Paint findings — December 7, 2026

## Pending acceptance

- VoiceOver/Switch Control play, Dynamic Type XXXL, physical device audio/haptics and app switching. The bounded real-touch journey passed in48043314945.
- StoreKit sandbox purchase/cancel/pending/restore/refund and unfinished-transaction redelivery. Native ledger tests do not prove Apple transport behavior.
- Ad SDK no-fill/early-close/reward/failure timing and privacy/consent configuration in actual release regions.
- New-build icon on the home screen, signed archive privacy report, App Store product/signing/configuration/account readiness.
- Historical Catalyst test branch needs a separate integration/native verification pass before claiming current Mac support; the primary app is iOS.

## Product limitations retained for review

- The two-star tier is unreachable: every solved canvas contains exactly target.count pours and undo refunds poursUsed. Keeping undo free is explicit product intent; changing stars needs a deliberate design revision.
- Extra pours do not repair wrong bands or increase the six-band capacity. Free Undo/Restart remain the actual recovery mechanisms. Do not market the booster as required to win.
- A verified consumable refunded after being spent is not clawed back; later revoked events never grant additional inventory. There is no server account or cross-device consumable inventory. Legacy pre-ledger purchase IDs cannot be reconstructed from old local counts.
- Current snapshot encoding is validated before restore, but malformed run records are ignored; unlike paid inventory they contain no purchased balance. Paid ledger corruption fails closed and preserves the file.
- Refill consumption and the changed level save use separate stores; the transaction grant ledger does not provide atomic crash recovery across spending a refill and saving its effect on the level.

## Native evidence (December 8)

- Run 48028997248: production engine suite/build passed; game screenshots were gray and first SpriteKit animation did not settle.
- Run 48035040471 at `40b0ad7`: renderer correction verified; all 11 scene checks passed and level 1/50/win screenshots render. Both Codex and Muse inspected the level captures independently.
- The second run stopped before XCTest on `put(name, **value)` versus `name=mode`. `abafee4` renames the helper parameter, fixing both configuration and target call sites. Full local generator fixture execution and Ruff passed; native XCTest subsequently passed in the runs below.
- Baseline 48043314945 at 6ea3cba passed all 50-level engine/ledger/determinism checks, 11 scene checks and the actual 67.652-second XCTest journey. The generator issue is verified closed; actual pour/win/Levels PNGs inspected.
- Final 48051252757 at 23fb621 (production app 8dd44d7) repeats all checks successfully and passes the real touch journey in 86.925 seconds with zero failures. Intel execution and both x86_64/arm64 app slices are recorded. Preceding ARM allocation failure 48048368035 executed zero steps; the bounded standard Intel fallback resolved the infrastructure block.

## Visual direction (December 8)

- Muse initially called its September29 gameplay mockup accepted. Asked for the original quote/date, Muse corrected this: there is no recorded Henry approval of that gameplay image. The rev-2 icon is approved. A later tilt-to-pour concept conflicts with the locked target-band game and is not this task's target.
- Current screenshots are simpler than the proposed glossy card/beaker/star-field presentation; visual direction was presented to Henry and remains unresolved. No new art generated or wired.
- CLOSED: baseline returned-to-levels screenshot had a black title on purple with weak contrast. The six-line explicit white title correction in 8dd44d7 is verified by the actual final returned-to-levels screenshot from 48051252757. Visual redesign remains a separate unresolved decision.

Muse's first source review incorrectly cleared third-win ad pacing and privacy readiness; Codex requested corrections. Python ports are supporting reasoning, not execution of production Swift.
