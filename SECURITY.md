# Security Policy

PaycheckGuard is a privacy-first household budgeting app. Everything it knows about your
money stays on your device. This document describes the security and privacy posture, the
guarantees the code is built to uphold, and how to report a problem.

## Supported versions

| Version | Supported |
| ------- | --------- |
| 0.1.x   | ✅        |

## Reporting a vulnerability

Please **do not** open a public issue for a security or privacy defect.

- Email: security@haminstudio.com
- Include: affected version, iOS version, device, reproduction steps, and the impact you
  observed. Do not attach real financial data, receipts, or a full local data file.
- You will receive an acknowledgement within 5 business days. We aim to ship a fix or a
  mitigation plan within 30 days for confirmed issues.

We do not run a paid bounty program, but we credit reporters in release notes unless
requested otherwise.

## Data handling model

PaycheckGuard is local-only by design:

- **No accounts, no servers, no network calls.** The app contains no networking code and
  no third-party SDKs.
- **No analytics, no tracking, no advertising identifiers.** `PrivacyInfo.xcprivacy`
  declares `NSPrivacyTracking = false`, zero tracking domains, and zero collected data
  types.
- **Single storage location.** All app state is a JSON document written to the app's
  `Documents` directory through `ProtectedFileWriter`.
- **File protection.** Writes request `NSFileProtectionComplete` and are performed
  atomically, so a crash can never leave a half-written file. On macOS (where data
  protection classes do not exist) the protection attribute is intentionally skipped.
- **Corruption is never silently overwritten.** If the stored JSON cannot be decoded, the
  file is moved into `Documents/Quarantine/` with a timestamp before the app continues
  with a fresh, empty state. The damaged file is preserved for recovery and is never
  deleted or replaced by a new save.
- **No logging of financial values.** SwiftLint forbids `print`, `NSLog`, and direct
  `UserDefaults` access in this repository; user-facing errors are surfaced in the UI.
- **On-device OCR only.** Receipt scanning uses Apple's Vision framework locally. Images
  never leave the device and are not persisted by the app.
- **Zero third-party runtime dependencies.** Anything that runs is Apple-provided or
  audited in this repository.

### What is *not* protected

- The data file is readable by anyone who can unlock the device and access the app
  container (for example via a full device backup). PaycheckGuard is not a password vault
  and does not encrypt its JSON beyond the platform's file protection.
- Exported backups are plain JSON written to the export destination you choose. Treat
  them like any other financial document.

## Cross-app import (optional)

The app can read a monthly net-pay summary, but only if you opt in:

- Shared App Group container `group.com.haminstudio.finance`, file `monthly-net-pay.json`.
- Deep link `paycheckguard://import-income?net=<amount>&hourly=<rate>&currency=<ISO4217>`.

Both paths validate and clamp input (non-negative amounts, well-formed 3-letter currency
codes) and never execute or render untrusted content. The import is a convenience: the app
works completely standalone when income is entered manually.

## Threat model summary

| Threat | Mitigation |
| ------ | ---------- |
| Data exfiltration via network | No networking code, no SDKs, cleartext URLs rejected by lint |
| Financial values in logs/CI | `gitleaks` in CI, lint bans `print`/`NSLog`, no secrets in the repo |
| Partial/corrupt writes | Atomic writes plus explicit error surfacing |
| Silent data loss on corruption | Quarantine-and-preserve, never overwrite |
| Malicious deep-link payload | Strict parsing with validation and rejection |
| Jailbreak / forensic extraction | Relies on iOS data protection; not in scope beyond file protection |

## Dependency policy

Third-party runtime dependencies are not accepted. Tooling (XcodeGen, SwiftLint,
gitleaks) runs only in development and CI and is pinned by the workflow.

## Hardening checklist for contributors

1. Never add a network client, analytics SDK, or crash reporter.
2. Never log amounts, income, receipt text, or category names.
3. Never weaken `ProtectedFileWriter` guarantees (atomicity, protection, quarantine).
4. Never commit real financial data, device backups, or exported JSON.
5. Run `swiftlint lint --strict` and the unit test suite before opening a pull request.
