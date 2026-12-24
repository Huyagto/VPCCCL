# Scan 1.1.48: verified completion and queue continuation

This release contains the crash recovery, account/file-scoped progress, queue persistence and history migration described in `VALIDATION-Scan-v1.1.47.md`, plus:

- **Lưu và đóng** saves the current queue before requesting cancellation, prevents dispatch of another box, waits for worker cleanup and closes. The saved active/pending selection is retained for continuation. A failed save prevents closing; disposal cannot overwrite the snapshot with an empty grid.
- A supplementary date search stops once every source PDF has been confirmed. The primary date scope still checks separate dossiers sharing a CC; those checks are not shortened.
- Expected `no such alert` responses remain normal control flow and no longer flood the Scan error log. Real WebDriver errors are still logged and classified.

## Passing verification

`scan_crash_recovery.ps1` crashes an isolated actual Chrome renderer, replaces the session, remaps the original caller and restores the exact date/page/dossier. `scan_resume.ps1` proves interrupted 2/3-file continuation, account and changed-manifest isolation, unconfirmed-file preservation and recovery beyond three failures. `scan_queue_restore.ps1` verifies actual WinForms restoration, counts/order/selection, consumed-source handling and the newest saved state after disposal.

`scan_pause_queue.ps1` verifies a running worker plus one pending box: Save and Close refuses a forced failed save, then succeeds once saving works, waits for cleanup and starts no pending worker. Both jobs remain in the final snapshot for continuation. `scan_fallback_complete.ps1` proves the supplementary search ends at complete verified PDF coverage. Existing shared-CC, skip-existing-file, reconnection, read-recovery-gate, pagination and queue-failure-continuation checks pass. Offline fixtures upload no files to CENM.

## Actual deployment audit

1. Captured the old window's exact 16 current boxes through Windows accessibility, with their existing local D folders. Saved that queue before stopping the idle old application normally. Stale older queue directories were not substituted for the actual visible list.
2. Preserved Z originals; copied 2,399 history files into D and imported 132 verified dossier rows, under the saved account, after filename/CC/date/mtime and 262 byte-hash checks. Those rows cover 131 distinct PDFs across three boxes; shared CCs explain the difference.
3. Restored all 16 selected boxes. Thung 126 recovered 73/78 distinct PDFs, Thung 127 46/70 and Thung 128 12/44. The 1.1.47 continuation uploaded and immediately verified the five missing Thung 126 PDFs. Its durable state survived the safe transition to 1.1.48.
4. The 1.1.48 worker `queue-3b06145e1a1a4d3eab464dacc834e4ab` finished Thung 126 with **State=completed and 78/78 confirmed PDFs**. The completed history record is present. It then started Thung 127 automatically.
5. The saved queue contains exactly the original remaining **15 boxes**, with paths and order compared in UTF-8 against the original UI capture. No rows disappeared or were added. UI PID 23468 remains responsive. This proves current continuation, not completion of all remaining boxes.
6. Eight embedded production modules match current source and parse successfully. The package SHA-256 matches its checksum file; D and Z packages match. Old releases were archived reversibly and the stale Z migration snapshot was retired to avoid replaying the migrated queue.

Evidence: `tests/results/scan-deployment-148.json`, `scan-148-live-runpath.txt`, `live-scan-queue-ui.json`, and the named test outputs. Raw production logs and progress are under `D:/VPCCCL/CENMScan-backup`. Current software and guide are in `D:/VPCCCL/dist`.

Z became temporarily unavailable during validation while the D continuation kept working. The active Scan now stores its worker, profiles, logs, queue and progress locally under D; it does not require Z for this existing queue's PDF input or progress. No Audit worker was interrupted, and no saved attachment was deleted or replaced.
