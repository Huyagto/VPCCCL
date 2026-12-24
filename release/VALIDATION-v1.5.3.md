# Audit 1.5.3 validation

The integrated Audit owns one primary signing worker and two read-only Chrome assistants. The former standalone Parallel signing entry point is not packaged.

## Requirements and evidence

| Requirement | Evidence |
| --- | --- |
| One window, one Start/Stop, two assistant bars | `tests/audit_pipeline_ui.ps1` inspects the packaged form, counters, resume control and absence of standalone Parallel resources. |
| Assistants never sign or enter PIN | Reader has no token module or PIN input. `tests/audit_pipeline_integration.ps1` uses three actual Chrome instances and verifies zero primary changes during read-ahead and only primary mock signing afterward. |
| Skip already signed/empty dossiers, process unsigned files | Integration fixture skips six dossiers and processes four pending dossiers. Fresh pending evidence overrides historical signed cache. `audit_prefetch.ps1` checks account/run/date/identity/expiry and malformed data. |
| Resume without starting over | `audit_resume.ps1` verifies resuming four of six completed records opens only the remaining two; live 2024 continuation retained cumulative counts across upgrades. |
| Bound work and avoid page thrashing | `audit_reader_bounds.ps1` and integration `-MultiPageIdle` check disjoint lanes, twelve-row look-ahead and idle page stability. |
| Recover readers without stopping signer | Integration `-ReaderFailureRecovery` replaces a failed source. `CENM_TEST_REPEATED_READER_FAILURE=1` forces three failures per lane before recovery on the same source. Retry delay grows to 120 seconds and checks cancellation/source changes every 250 ms. |
| Stop and clean up owned processes | Integration `-CancelDuringStartup` and job-object ownership checks; reader stop does not close the primary session. |
| Automatic PIN | Native watcher fixture checks one fill/submit and wrong-process/nonempty-field guards. Live YTS and Audit run without elevation; saved binary approval matches. No PIN is stored in reports or reader data. |
| Portable data and responsive history | Reports/progress/read-ahead live under CENMAudit beside dist; existing history pagination retained. Windows DPAPI credentials require re-entry when changing Windows account/machine. |

## Performance evidence

Controlled benchmark (`tests/results/pf-c7622f93d41b/benchmark.json`): same 30 simulated dossiers, ten mock signatures, zero actual signatures. Baseline 32.976 s; pipeline including reader startup 18.691 s (43.32% less time); primary dossier loads 30 to 13. This is not a promise of equivalent real Token speedup.

Real 2024 run on 1.5.2 continued successfully beyond 700 confirmed signed files with zero failed files in its cumulative counters. A long-running reader later failed at scope setup; 1.5.3 replaces the two-attempt lifetime limit with cancellation-aware retry/backoff. Real CENM update/confirmation and Token latency remain part of signing; signature verification is retained.

Production switch to 1.5.3 retained Resume=true and the authorized year 2024. Cursor resumed page 34 of the January partition, rather than page 1. Cumulative confirmed signatures advanced from 720 to 732 with zero failed files. Lane 1 encountered repeated page-idle timeouts and subsequently recovered on the same primary source, producing fresh pending observations; lane 2 also produced observations. Network/interface failures can still trigger reader recovery; the primary remains independent and freshly reads pending dossiers.

The year-long production batch need not finish to validate the app release. It must remain resumable, and its reports must be preserved.
