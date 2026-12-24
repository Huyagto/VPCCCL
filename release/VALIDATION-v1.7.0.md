# Audit 1.7.0 validation

## Requested behavior and evidence

| Requirement | Current evidence |
| --- | --- |
| Show the missing 2020 history | Default source is all reports plus progress and default status is all rows. The deployed 1.7.0 window was opened and its year filter set to 2020 through native window controls; `tests/results/live-history-170-2020.png` shows real 2020 records. No signing was triggered by this inspection. |
| Include Z history and unfinished progress on D | All eleven source progress CSVs on Z were compared with the corresponding files on D: eleven matched, zero missing, zero different. The earlier import retained 6,270 raw progress rows and 6,128 signed-dossier keys, with backups under CENMAudit/imports. History now discovers progress CSVs directly, including live local runs; it does not require Z to remain connected. |
| Show saved progress before starting | `audit_progress_preview.ps1` proves completed 2020 bars, September page 21/32 and recognition of the two 2022 half-year scopes. Choosing 2022 can recover the saved two-part layout. No worker starts during preview. |
| Year and useful additional filters | Year, month, signature status, unfinished/completed progress, search across dossier/notary/file/error, and clear filters. `audit_history_filters.ps1` verifies combined filters, signed siblings, legacy yearly records narrowed to a known month, new complete/empty snapshots suppressing removed attachments, and checkpoint-only changes invalidating the index. |
| Preserve current progress independently of report copies | Progress metadata is associated with the dossier even when a newer report supplies its latest file status. Tests prove that a newer report cannot hide the saved unfinished scope. |
| Retry only the selected unsigned/failed files | History expands file checks into file rows and groups selected filenames into retry requests. `audit_retry_entry.ps1` runs the actual child PowerShell stdin entry and period grouping; only dossier 101/file B reaches the worker. `audit_retry_files.ps1` proves only B is submitted while A and C are untouched, duplicate aliases submit once, invalid/missing/ambiguous targets do not widen the scope, and already-signed targets are skipped. |
| Independent retry while a batch is active | A priority operation waits for the shared Token mutex, cancels the owned worker between dossiers, awaits cleanup, runs a separate selected-file job/report and resumes the original scope. `audit_history_retry_coordinator.ps1` checks ordering, the actual mutex boundary with a fixture mutex, user Stop preventing automatic continuation, error continuation, and encrypted in-memory preservation of non-remembered inputs. No parallel signing worker is started. |
| No lag from large history | The UI shows fifty rows per page and twenty report choices at a time. Indexing runs off the UI thread and is reused for filters; all rendering is marshalled explicitly to the UI thread, preventing stale mixed rows during rapid changes. Existing pagination tests cover 237 rows, selections across pages/filters, full long-text details, shared-file reads and 100-line logs. |
| Live updates without losing a selected page | A visible unselected first page refreshes when files or checkpoints change. Deeper pages and pending selections retain their view and offer an update indicator. |
| Keep original batch progress | 1.6.0 was stopped at a verified dossier boundary. 1.7.0 resumed year 2024 with Resume=true. Production log `run-20261212-083245-fac871.jsonl` confirms additional SIGNED results in May 2024 and zero failed files in that new part at validation time. No production retry of the historical failed files was initiated without a user selection. |
| Package integrity | `dist/CENMAudit-v1.7.0.exe` checksum verified. Seven embedded production modules match current source text; compiled C# sources predate the package. No PDF/OCR workflow was reintroduced. |

## Real-data inspection

The read-only packaged history query discovered 32 report/progress files at inspection time. The initial background query completed in about 1.0–1.2 seconds; the year-2020 view displayed only its first fifty rows. The 2022 failed/unconfirmed filter exposed 33 retryable file rows. These counts describe the saved history and are not claims that those files have been retried on CENM.

Other passing checks: unified pipeline UI, encoding, PIN permission preflight, history import/idempotence, stored CSV import/conflict protection, resume after interruption, actual queue entry, native TC checkbox/signature verification fixture and the three-Chrome read-ahead integration fixture. Fixture tests create no real signatures.

Usage is documented in `dist/HUONG-DAN-CENM-1.7.0.txt`. The original Z files, credentials and PIN were not copied over D's credential settings; reports and progress remain portable under CENMAudit.
