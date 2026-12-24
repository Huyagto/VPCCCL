# Chrome / Brave same-account recheck

Later real-signing trials supersede the limited read-only observations below: [Chrome + Brave + Edge signing trial](BROWSER-SIGNING-TRIAL-20261212.md). All three browsers completed distinct real signatures concurrently on the same account, with persisted TC checks. Initial setup failures remain documented rather than treated as proof of a browser-count restriction.

The one-signing-worker limit is an application policy, not evidence of a CENM browser-count restriction. `Enter-CenmAuditTokenLease` uses the Windows mutex `Local\CENMAudit-Viettel-Token`; the main fast path holds that lease across a dossier. A manually operated Brave window does not participate in that mutex.

The running Audit also has two authenticated, read-only Chrome helpers. During inspection their read counters were 571 and 552 while the main browser continued signing. Thus multiple browser contexts already issue authenticated requests for the same account.

## Brave experiments

- Used isolated Brave Chromium 159.0.8154.59 profiles, leaving the user's personal Brave profile unchanged. Confirmed that the saved credential identity matches the running Audit account, without printing either credentials or session values.
- Independent-login probes reached the CENM menu; one reached the dossier page with the expected account and retained that page through 15 checks. A later native-list probe recorded one successful callback before encountering a protocol/dialog failure. These are session/page observations, not successful additional signatures.
- Other fresh-login trials encountered a CENM connection dialog. Audit read retries occurred during some of those windows and Audit subsequently continued producing confirmed signatures. This is evidence of observed interference/instability during the trials, not proof that two logged-in browsers are categorically forbidden or that every concurrent login fails.
- Tested Brave with a copy of the existing session through the production read-ahead implementation, using matching ChromeDriver 159. The first attempt collided with Audit's success alert during capture. A subsequent capture at the Token mutex boundary reached the interface but failed in date-scope setup with a connection alert. It confirmed no dossier reads. Do not describe that test as a stable shared-session Brave result.
- No probe submitted a Brave signing request. The user's reported manual signing success is consistent with the absence of an application mutex in Brave, but the probes do not establish the speed or reliability of two automatic signing workers.

An early probe's signature counter compared UTC and local `DateTime` values and is invalid; its result is explicitly marked superseded. Later probes filter log timestamps with `DateTimeOffset.UtcDateTime`. Do not use the early counter of 995 as a measurement of signatures during that short test.

Raw diagnostics are retained under `tests/results/brave-*`, with access restricted to the current Windows user, SYSTEM and administrators. Session/cookie values were used only in memory or in the isolated browser's own profile, never in the report. Experimental sources are archived in `tests/results/brave-probe-sources`; the guarded, read-only reader diagnostic is under `tests/manual`.

No production executable or signing concurrency setting was changed. A future two-signing-worker trial needs disjoint files, explicit per-file ownership and confirmed persisted TC results; account coexistence alone cannot measure that behavior.
