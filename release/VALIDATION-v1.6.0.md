# Audit 1.6.0 — signing speed and correctness

## Scope

The app signs unsigned TC attachments, with one signing Chrome and two read-only assistants in one window. Legacy PDF content comparison, OCR and deferred PDF review are removed from the app. Native CENM/Token file transfer for creating a signature remains necessary.

## Completion evidence

| Requirement | Authoritative evidence |
| --- | --- |
| Remove old PDF workflow | Packaged UI test verifies no comparison mode and no OCR/PDF-review resources. The three legacy modules were moved out of production sources into `release/archive/legacy-pdf`; build no longer embeds them and WebDriver no longer imports them. Source CLI requires explicit signing mode rather than silently converting a former read-only invocation into signing. |
| Reduce unnecessary dossier loads | `audit_observed_read.ps1` compares the actual embedded 1.5.3 implementation with current source on the same actual Chrome fixture. Delayed callback: two loads / 5.779 s became one verified load / 2.809 s. No actual signing in this benchmark. |
| Reduce waiting without losing confirmation | Observed request completion uses a 250 ms quiet window while pending requests, postbacks, document readiness, row identity and post-sign server reload remain checked. Unobserved paths retain the conservative wait/reload fallback. |
| Stable read-ahead | Reader copies the source locale and branch context as well as authentication context, in memory. This avoids recursive error-translation requests caused by missing locale. Integration fixture now requires correct locale/branch/opener context. Real 1.6.0 readers both reached page 39 with 11 and 16 observations and no reader failures at validation time. |
| Correct file and no duplicate signature | `audit_token_flow.ps1 -NativeGridMark` checks native X selection, another selected file blocking, signed-file skip, changed filename with same ID blocking, bounded retry, unconfirmed result and continued processing. Three successful simulated signatures each require post-sign reload. Real active report had 821 confirmed rows and zero repeated confirmed dossier IDs. |
| Avoid missing added attachments | New scans no longer skip a dossier solely on a historical signed cache entry. They inspect current attachments or valid fresh read-ahead evidence. Explicit resume still preserves the saved run. `audit_signed_fast.ps1` verifies fresh checks on a new pass without per-file clicks for signed files; prefetch tests check stale/corrupt/account/run/date isolation. |
| Preserve progress and history | Resume test interrupts after four of six dossiers and opens only the remaining two. Packaged history tests preserve all 79 bundled records, import deduplication and portable paths. Signing status replaces deferred-PDF categories; 50-row pages, 20-report pages and 100-line logs remain verified. |
| Live deployment | 1.5.3 stopped between dossiers while holding the shared Token mutex. 1.6.0 resumed the authorized year 2024 with Resume=true, saved counters and the existing report. Reports now use ContentStatus=NOT_REQUIRED and SignatureStatus=SIGNED. |
| Package integrity | Built `dist/CENMAudit-v1.6.0.exe`; SHA256 verified and eight embedded production modules compared byte-for-text with current source. `git diff --check` passes. Older Audit binaries are archived; dist retains the newest Audit and Scan. |

## Performance interpretation

The controlled delayed-read benchmark measures a 51% reduction for that specific loading path. It does not measure real Token throughput.

An early production sample of ten confirmed dossiers averaged 12.677 seconds per dossier, including 9.206 seconds in Token signing/confirmation, with zero fallback reads and zero failed files. The preceding 1.5.3 sample of fifty other dossiers averaged 14.312 seconds, including 9.797 seconds in Token signing/confirmation, with seven fallback reads. These are different real dossiers and cannot establish a controlled percentage improvement. Saved summaries: `tests/results/baseline-153-before-160.json` and `tests/results/runtime-160.json`.

The measured avoidable duplicate load is removed. CENM persistence latency and cryptographic Token execution remain external costs; confirmation is retained rather than declaring an unverified signature successful.

Other passed checks: pipeline UI/encoding/integration and multi-page idle, prefetch bounds, resume, single Token lease, row selection, page idle, history/pagination, PIN permission preflight, queue entry and transport no-replay behavior. The year 2024 production batch continues; this release does not claim that the entire year is finished.
