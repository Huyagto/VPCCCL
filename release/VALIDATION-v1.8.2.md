# Audit 1.8.2: measured production signing optimization

## Finding and change

Read-only inspection of the running CENM page and its actual `pcchs_hs1.js` confirmed that `XACNHAN_KY_KQ('OK')` already invokes `pcchs_hs_P_CHUYEN_HANG(0)` after the server accepts a signature. Audit previously waited for the resulting TC mark and then triggered another complete dossier read. The second read repeated unrelated dossier services as well as attachment loading.

The new observer reuses the native reload only when all of the following hold: the page was idle when armed; the server callback acknowledged OK for the exact dossier/file; a new native reload request was observed; its callback returned the expected dossier ID; the current dossier still matches. Audit then waits for page activity to settle and independently reads the exact attachment ID/name/type/notary number and native TC column again. Missing or mismatched evidence uses the previous explicit reload. Recovery/journal read checks always use explicit reloads and cannot reuse an earlier signature's observation.

Observers call the original CENM functions unchanged. They do not alter signing requests, serial validation, permissions, certificate selection or Token processing. Their wrapper flags preserve the existing read observer, avoiding an accumulating wrapper chain. One Token signer, two read-only assistants, portable history, strict completion and retry controls remain intact.

## Measurements

Instrumentation records dossier selection, attachment reading, Token preparation/click, wait for TC, reload verification and finalization. It records IDs and durations, never credentials, PIN, PDF bytes or session tokens.

The first production experiment used 20 confirmed files in four alternating blocks (250/125/125/250 ms). Token processing averaged 9.964 seconds at 250 ms versus 9.742 seconds at 125 ms. This approximately 2% difference is small relative to network variation and does not justify adopting 125 ms. The production default stays 250 ms.

Artifact: `tests/results/live-speed-dad9b67d36244e91922fe02d243ff7ef/`. These files are distinct dossiers and results are observational, not an identical-document benchmark.

A separate production experiment compared explicit extra reload against verified native reload reuse at the same 250 ms quiet setting, with four alternating five-file blocks (explicit/native/native/explicit). All 20 real files were confirmed SIGNED, with no recovery waits or unconfirmed outcomes in the measured sample.

| Measurement | Extra explicit reload, 10 files | Verified native reload, 10 files |
| --- | ---: | ---: |
| Median whole dossier time | 14.551 s | 10.895 s |
| Mean whole dossier time | 17.135 s | 13.327 s |
| Median Token step | 10.502 s | 8.110 s |
| Mean reload verification | 3.728 s | 2.211 s |

Whole-dossier elapsed time fell 25.1% by median and 22.2% by mean in this sample. This is a comparison of adjacent, different dossiers, not repeated signing of identical documents; file sizes and server/network delays vary. One explicit-reload dossier took approximately 29 seconds without failing. The result supports removing the redundant load, but does not prove an absolute maximum throughput or promise the same gain for every dossier.

Artifact: `tests/results/live-speed-d311a7a3bd3e4cc9848a16023dcb87cc/summary.json`, with per-file phases and dossier timings beside it. After measurement, `performance-tuning.json` was removed, restoring the production 250 ms default with verified native reload reuse enabled. The next real file also completed with reuse enabled.

Read-only browser resource timing inspection found that the CENM signed-file update service could itself take about 4.3 seconds in the initial sample, while the unsigned-file read took about 0.1 second. Remaining server processing cannot be removed by shortening local sleeps. CENM has a native loop over selected attachments, but its inspected callback can continue after an error or a ten-second timeout; this change does not activate that broader signing mode.

## Checks

An actual headless Chrome fixture reproduced CENM's native OK callback and automatic reload. Three files required nine dossier reads with the old code and six with the new code, while every file received exactly one signing request and a confirmed server-side simulated signature. An invalid acknowledgement forced nine reads again, proving fallback remains active. Artifact: `tests/results/sign-speed-1cd4a4d3ea084283beb8d14fbae49300/benchmark.json`. Fixtures use no real CENM credentials or signatures.

Passing regression checks: Token flow, lost-response signing journal/PIN guard, incomplete-file retry/resume/cancellation, history filtering, actual retry controls and packaged Vietnamese output.

The authorized 2024 signing run was stopped between dossiers and resumed safely through instrumentation version 1.8.1, then 1.8.2. The speed experiments only change reload handling for the existing run; they do not create a second signer or choose a separate batch of historical files.
