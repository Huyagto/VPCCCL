# Audit 1.8.0: recoverable failures and verified completion

## Changes

- Audit connection failures remain recoverable after the previous three-attempt read limit. Retry delay increases from 5 seconds to at most 60 seconds; Stop remains responsive. Startup errors also retain a manual recovery path.
- The main window exposes **Thử lại ngay** while waiting. Unresolved file passes retry twice automatically, then wait for manual recovery instead of terminating the task. Permission and non-recoverable faults require manual recovery. Server acknowledgement checks can continue automatically without submitting another signature.
- A queue part returns successfully only after its pending dossiers/files are verified. Resume uses the latest dossier result, preserves pending pages independently of the last visited page, and rejects a partially processed multi-file dossier even if its aggregate status says SIGNED.
- Legacy completed checkpoints are checked against their latest file records. New verified snapshots include a completion version and report length for fast reopening. Signature counters count latest dossier rows instead of all retry records.
- A durable account/file-scoped journal is written before clicking Token signing. Lost responses require fresh native state checks; observed success never triggers another submission. Unacknowledged submissions require a cooldown and two fresh unsigned reads before retry. Previous PIN attempts remain guarded. Journals contain no credentials, PIN or session token.
- One signer and two read-only assistants remain in one window. PDF/OCR comparison remains removed. The mandatory post-sign dossier reload and native TC confirmation remain enabled.

## Verification

`audit_completion_retry.ps1` exercises a six-dossier, three-page model: a failed file on page 2 remains pending even after page 3; resume opens only that dossier, then permits completion. It also checks later failures overriding old successes, incomplete multi-file rows, five consecutive connection failures recovering, manual recovery after file retries, automatic acknowledgement-only checks, and cancellation while waiting.

`audit_completion_comparison.ps1` extracts the actual 1.7.0 modules and reproduces their normal return to the queue despite an unconfirmed file and an unfinished checkpoint. The new version rejects that same outcome until recovery.

`audit_signing_journal.ps1` verifies the record exists before the click, exactly one click after lost acknowledgement, two fresh unsigned reads before retry, no resubmission after observed success, corrupt-newest-record blocking, and PIN guards. `audit_retry_controls.ps1` exercises the actual compiled WinForms button and request file; it cannot bypass the uncertain-submission cooldown. `audit_completion_store.ps1` verifies native legacy completion checks and duplicate-free counters.

Other passing checks: interrupted resume, actual selected-file child entrypoint, selected-file restrictions, progress preview, history filters/paging, independent history retry coordinator, shared-session queue entry, pipeline UI and Vietnamese encoding, PIN permission preflight, actual-Chrome already-signed fast path, and Token state/selection flow. Fixtures make no real signatures.

## Speed measurements

Actual headless Chrome, identical four-file fixture, two trials each; every run confirms 4/4 simulated signatures, exactly four requests and eight dossier loads, including the mandatory post-sign reload. No CENM account, PIN or real Token is used.

| Profile | Mean seconds for four files |
| --- | ---: |
| Packaged 1.7.0, 250 ms quiet window | 4.388 |
| Current 1.8.0, production 250 ms | 4.174 |
| Current code, experimental 125 ms | 3.374 |
| Current code, comparison 750 ms | 8.336 |

Artifact: `tests/results/sign-speed-e72ebc013d7d4624b3c39603c978e911/benchmark.json`. The roughly 5% difference between the two 250 ms profiles is a small fixture result, not proof of a real-world speed gain. The 125 ms experiment is about 19% faster in this short artificial workload; it is **not deployed**, since this fixture does not validate all real CENM asynchronous update patterns.

Production observation before the upgrade: last 50 confirmed SIGNED dossiers, mean 14.799 seconds, median 12.697 seconds. Initial production 1.8.0 sample: 10 confirmed SIGNED dossiers, mean 15.128 seconds, median 13.076 seconds. These are different dossiers/time windows, including recovery of previously unfinished April work, so they are not a controlled speed comparison. They do not establish an improvement or an absolute maximum. Current throughput in that sample is approximately four confirmed dossiers per minute; server, network and Token latency dominate. Raw summaries: `tests/results/live-baseline-170.json` and `live-current-180.json`.

## Deployment

Stopped 1.7.0 at a Token mutex boundary, waited for worker cleanup, opened `D:/VPCCCL/dist/CENMAudit-v1.8.0.exe`, and verified persisted year 2024, SignOnly and Resume before continuation. No PIN was entered by the tools. Production log `run-20261212-092324-a35dc6.jsonl` records successful automatic PIN handling, native post-reload TC confirmations and zero failed files in the observed continuation.

The stricter resume recovered dossier 20240417174896, whose prior record contained TOKEN_PERMISSION_DENIED, and continued into previously unprocessed April dossiers. January–March retained their verified history. This is evidence of recovery, not a claim that the entire 2024 run has finished.

History and portable data under CENMAudit, including the earlier Z-to-D import, are retained. The old executable is archived reversibly after successful deployment; source and the latest package checksum are verified separately.
