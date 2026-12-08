# Pour Paint findings — December 7, 2026

## Pending acceptance

- Real touch/VoiceOver/Switch Control play, Dynamic Type XXXL, physical device audio/haptics and app switching.
- StoreKit sandbox purchase/cancel/pending/restore/refund and unfinished-transaction redelivery. Native ledger tests do not prove Apple transport behavior.
- Ad SDK no-fill/early-close/reward/failure timing and privacy/consent configuration in actual release regions.
- New-build icon on the home screen, signed archive privacy report, App Store product/signing/configuration/account readiness.
- Historical Catalyst test branch needs a separate integration/native verification pass before claiming current Mac support; the primary app is iOS.

## Product limitations retained for review

- The two-star tier is unreachable: every solved canvas contains exactly target.count pours and undo refunds poursUsed. Keeping undo free is explicit product intent; changing stars needs a deliberate design revision.
- Extra pours do not repair wrong bands or increase the six-band capacity. Free Undo/Restart remain the actual recovery mechanisms. Do not market the booster as required to win.
- A verified consumable refunded after being spent is not clawed back; later revoked events never grant additional inventory. There is no server account or cross-device consumable inventory. Legacy pre-ledger purchase IDs cannot be reconstructed from old local counts.
- Current snapshot encoding is validated before restore, but malformed run records are ignored; unlike paid inventory they contain no purchased balance. Paid ledger corruption fails closed and preserves the file.

Muse's first source review incorrectly cleared third-win ad pacing and privacy readiness; Codex requested corrections. Python ports are supporting reasoning, not execution of production Swift.
