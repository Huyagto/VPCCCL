# Scan 1.1.47: crash recovery, durable queue and verified progress

## Reported failures

The supplied Thung 126 log reports Chrome `tab crashed`. The old classifier rejected this as an ordinary unknown WebDriver error, bypassing reconnect recovery. Thung 123 exhausted the three read/page-reload attempts and terminated its worker.

The new classifier recognizes renderer crashes, lost sessions and unreachable Chrome. When refreshing the owned browser fails, Scan closes that browser and creates a new owned session, reauthenticates, and restores the current date range, page and dossier. Session arguments retained by callers are routed to that new owned session. An exited owned ChromeDriver can also be restarted.

Recoverable failures inside a box remain in the current worker: wait 5–60 seconds, recover, and resume verified progress. A pending upload acknowledgement imposes at least a 30-second wait. Cancellation remains checked every 250 ms. Non-connection errors are not blindly retried; their rows remain available while the existing queue coordinator handles subsequent jobs.

## State and upload safety

- Queue snapshots are saved beside the app in `CENMScan-backup/queue-state`, with box metadata, row order, selection, counts and queued status. They contain no credentials or passwords. Live-owner PID/start-time/machine checks prevent automatically recovering another active window's queue.
- A restored window starts no workers automatically. Previous pending rows are selected for explicit continuation. Original snapshots are consumed only after the new window has saved its own copy. A disposal guard prevents DataGridView cleanup from replacing the saved queue with an empty list.
- `scan-progress/<account hash>` records each dossier only after immediate native file verification. The folder identity and entire PDF name/size/mtime manifest must match. Another account or a modified file manifest cannot inherit those confirmations. Repeated CC values remain tracked by dossier, with distinct-PDF counts retained.
- Confirmed rows are skipped on restart. Unconfirmed rows are re-read; the existing server attachment check and overwrite-decline path still run before any send. No deletion or replacement was introduced.
- History now follows the configured data directory even when the optional history environment override is absent.

## Existing queue migration

Read the old window through Windows accessibility before closing it. The authoritative live list contained 16 failed boxes, all with existing local D folders. This exact list superseded stale legacy queue directories, including folders already removed from the UI. The original 16 rows and their counts were saved on both Z and D before the old idle window closed normally. No old worker was killed.

Copied 2,399 history files from Z into D without deleting the originals. Encrypted saved credentials were copied only because the D credential file did not yet exist, under the same Windows user. The new Scan account differs from the running Audit account; no Audit interruption was required.

The reusable `Import-CenmScanVerifiedHistory.ps1` checks the account identity from the original worker log, latest report result per dossier, matching filename/CC/date range, unchanged timestamps, and SHA-256 equality between source and current PDFs before importing old confirmations. It imported 132 verified dossier rows across three current boxes after checking 262 file hashes. Thung 126 recovered 73 distinct PDFs out of 78; Thung 127 recovered 46/70 and Thung 128 recovered 12/44. This avoids confusing multiple dossiers sharing one PDF with distinct PDF counts.

## Verification

| Requirement | Evidence |
| --- | --- |
| Actual renderer-crash recovery | `tests/scan_crash_recovery.ps1` navigates an isolated real Chrome to `chrome://crash`, replaces its session and restores the exact date/page/dossier. No CENM account or upload is used. |
| Resume after interruption | `tests/scan_resume.ps1`: interruption after 2/3 verified uploads; restart opens only the third dossier. Changed PDFs and another account invalidate the saved confirmations. Five consecutive recoverable failures reach a successful sixth pass. |
| Durable queue and normal close | `tests/scan_queue_restore.ps1`: actual WinForms restores rows, order, counts and continuation selection without starting workers; consumes the old snapshot after saving; a removed row stays removed in the newest snapshot after form disposal. |
| Preserve pending boxes after a failed worker | `tests/queue_continue.ps1`: failure retained, next box completes, completed row enters history, user removal does not remove history. |
| Preserve existing uploads | `tests/skip_existing_upload.ps1`, `shared_cc.ps1`, `reconnection.ps1`, `read_recovery_gate.ps1`, `pagination_recovery.ps1` pass. Existing, split or ambiguous files are never overwritten or deleted. |
| Real deployment | `D:/VPCCCL/dist/CENMScan-v1.1.47.exe` opened, restored exactly 16 selected rows and resumed the original queue. Worker `queue-cd72b5a2971341d39bd3f055cdc23ac5` logged real upload acknowledgements and immediate verification, reaching at least 77/78 PDFs while all 16 jobs remained saved. Final box/queue status is recorded separately at completion of this validation. |
| Package integrity | SHA-256 verified; eight embedded production modules match current source and parse successfully; D and Z package hashes match. |

The current Scan data directory is `D:/VPCCCL/CENMScan-backup`, with Chrome profiles, logs and state stored there. Original Z data remains available as a backup. This verifies the reported failure paths and state preservation; it is not a guarantee that CENM, the network or Windows can never fail.
