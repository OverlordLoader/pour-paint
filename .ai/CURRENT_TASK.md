# POUR-PAINT-COMPLETION-20261207

Henry: "talk with muse and complete this, make sure you and muse are thorough and detailed".

Intent: `.ai/contracts/POUR-PAINT-COMPLETION-20261207-intent.md`.
Source owner: dedicated Pour Paint Codex chat, branch `codex/pour-paint-completion-20261207` from main `15c1d1c`.
Muse acknowledged independent read-only review/native-test coordination on December 7. No overlapping source writer.
IN_SCOPE: Pour Paint gameplay, persistence, purchase/ad correctness, accessibility/layout, regression verification and release documentation.
OUT_OF_SCOPE: other games, approved icon redesign, paid services, main merges, signing, uploads/store submission, recurring jobs.
Native CI: one serial public macOS run for this repository after local gates; Muse must not duplicate it. No local heavy builds.
Preserve the unmerged Catalyst branch and prior history. Scratch files: `.ai/tmp/` only. Two meaningful approaches per failure.

December 8 evidence: bounded reliability verification complete in native48043314945 at6ea3cba (production3e776f3): all50 engine/ledger/determinism,11 SpriteKit checks and actual XCTest touch journey PASS. Screenshot attachments inspected. No source changes after this run; later documentation does not change tested behavior.
Still open: visual-direction choice (Muse's gameplay mockup is a proposal, not recorded Henry approval), low-contrast Levels title, physical-device/accessibility, StoreKit/AdMob and signed release/account acceptance. Do not call the entire product finished.
