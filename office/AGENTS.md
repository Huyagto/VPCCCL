# User preferences

- Passwords require at least 6 characters; longer passwords remain valid.
- Work on source and reviewable feature demos first.
- The active demo is Python: office/main.py launches the office/vpcc_office package. Keep UI in ui/, application services in services/, PDF processing in pdf/, and SQLite access in database/. Run with .venv/Scripts/python.exe. C#/PowerShell demo files are in office/legacy/dotnet and are reference only.
- Use the existing %LOCALAPPDATA%/VPCCOffice-Python-Demo directory. SQLite upgrades must back up existing databases, preserve users/password hashes, and keep PDF files separate from metadata. Do not migrate or delete legacy CENM history/signing journals implicitly.
- The user prefers printing without QR/digital-signature appearance layers. Default the viewer/print checkbox to hide signature widgets; never rewrite originals to implement this display preference. Keep full appearances in manual region-redaction preview so selections are accurate.
- Diagnostic cleanup must never target signing-journal, history, progress, queues, reports, credentials, documents, browsers, or drivers. Test results require the explicit in-app cleanup action.
- Do not build, package, or export Windows EXEs unless the user explicitly requests it. The user wants to review demo behavior before packaging and avoid unnecessary work.
- All interactive PDF edits must use services/drafts.py (memory-only). Update the main preview immediately; only explicit Save calls save_draft and registers a version. Preserve drafts on canceled navigation/close. Keep undo/redo and large-page preview working.
- CENM lookup uses integrations/cenm.py and ui/dossiers.py. Online login must verify with the server; local login is explicitly offline. Keep credentials out of logs/CLI/plaintext database, scope CENM caches to their account, and do not open a competing portal session while Scan/Audit is running.
- Installed project skills: vpcc-qt-ui and vpcc-development in the user's Codex skills directory. They contain concise routing and regression checks for this app.
