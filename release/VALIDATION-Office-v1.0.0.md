# VPCC Office 1.0.0 — 24/12/2026

Windows x64 release of the Python/PySide6 application. The old C#/PDFsharp executable is not used for this release.

## User-facing changes

- Versioned application identity, Windows icon and executable metadata.
- Offline F1 help, About dialog and a guide included with the portable ZIP.
- One active application per data directory; the second native instance displays the existing-instance message and exits without closing the first.
- Original document names, version numbers and accurate sizes in the library, instead of internal storage names.
- Frozen executable resource paths and bundled ChromeDriver 159.0.8154. Existing optional Scan/Audit tools can be found beside the EXE or in tools/dist.
- Existing local data directory remains unchanged. No user PDF, database, PIN, credentials or legacy signing history is embedded in the Office package.

## Verification

- All 37 Office tests passed after the final application changes.
- Actual UI interactions and screenshots reviewed at 1000 x 650: undo, redo, save, three toolbar tabs and CENM dock.
- Final built EXE independently passed disposable-data checks: SQLite, offline login, PDF import, memory-only draft, undo, redo, version save, unchanged original, Qt PDF rendering and UI screenshot.
- Native executable login responds and identifies version 1.0.0. A second native instance was tested and rejected correctly.
- Portable ZIP integrity checked. Archive entries inspected: no user PDFs, CSV history, database or credential files; bundled browser driver and icon present.
- Windows ProductName/ProductVersion/FileVersion verified. Authenticode signing is not configured.

EXE SHA256: `69CEC687606BAE883E87BE16632C2E8E26FE8D3DDF4D43CAC98FFF0F625463E3`.

## Scope of verification

CENM adapter/browser tests use a local fixture. Live Office login/lookup was not opened while Audit was running. Physical-printer output has not been certified. CENM Scan/Audit are separate tools and are not redistributed in this Office package. Unsaved drafts remain memory-only and are not recovered after abrupt termination.
