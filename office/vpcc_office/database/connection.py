"""SQLite connection, versioned schema and consistent backup before upgrading."""
from datetime import datetime, timezone
from contextlib import closing
from pathlib import Path
import sqlite3
from uuid import uuid4

SCHEMA_VERSION = 3
SCHEMA = (
    """CREATE TABLE IF NOT EXISTS users (
        id INTEGER PRIMARY KEY, name TEXT NOT NULL COLLATE NOCASE UNIQUE,
        salt BLOB NOT NULL, hash BLOB NOT NULL, role TEXT NOT NULL,
        disabled INTEGER NOT NULL DEFAULT 0)""",
    """CREATE TABLE documents (
        id TEXT PRIMARY KEY,
        relative_path TEXT NOT NULL COLLATE NOCASE UNIQUE,
        display_name TEXT NOT NULL,
        family_id TEXT NOT NULL,
        parent_id TEXT REFERENCES documents(id),
        version INTEGER NOT NULL CHECK(version > 0),
        sha256 TEXT NOT NULL,
        size_bytes INTEGER NOT NULL,
        mtime_ns INTEGER NOT NULL,
        page_count INTEGER,
        state TEXT NOT NULL CHECK(state IN ('active','trash','missing')),
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        UNIQUE(family_id, version))""",
    "CREATE INDEX documents_state_mtime ON documents(state, mtime_ns DESC)",
    "CREATE INDEX documents_parent ON documents(parent_id)",
    """CREATE TABLE events (
        id INTEGER PRIMARY KEY,
        actor_id INTEGER REFERENCES users(id),
        document_id TEXT REFERENCES documents(id),
        action TEXT NOT NULL, details_json TEXT NOT NULL DEFAULT '{}',
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)""",
    "CREATE INDEX events_document ON events(document_id, id DESC)",
    """CREATE TABLE preferences (
        user_id INTEGER NOT NULL REFERENCES users(id),
        key TEXT NOT NULL, value_json TEXT NOT NULL,
        PRIMARY KEY(user_id, key))""",
    """CREATE TABLE tool_runs (
        id INTEGER PRIMARY KEY,
        actor_id INTEGER REFERENCES users(id),
        tool TEXT NOT NULL,
        state TEXT NOT NULL CHECK(state IN ('starting','launched','failed')),
        process_id INTEGER,
        started_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)""",
)

SCHEMA_2 = (
    """CREATE TABLE cenm_accounts (
        user_id INTEGER PRIMARY KEY REFERENCES users(id),
        username TEXT NOT NULL COLLATE NOCASE UNIQUE,
        verified_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)""",
    """CREATE TABLE cenm_lookup_days (
        user_id INTEGER NOT NULL REFERENCES users(id), day TEXT NOT NULL,
        fetched_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        PRIMARY KEY(user_id,day))""",
    """CREATE TABLE cenm_dossiers (
        user_id INTEGER NOT NULL REFERENCES users(id),
        remote_id TEXT NOT NULL, day TEXT NOT NULL, scc TEXT NOT NULL,
        name TEXT NOT NULL, dossier_number TEXT NOT NULL, search_text TEXT NOT NULL,
        page INTEGER NOT NULL, PRIMARY KEY(user_id,remote_id,day))""",
    "CREATE INDEX cenm_dossiers_day ON cenm_dossiers(user_id,day,scc)",
    """CREATE TABLE cenm_pdf_cache (
        user_id INTEGER NOT NULL REFERENCES users(id), dossier_id TEXT NOT NULL,
        attachment_id TEXT NOT NULL, document_id TEXT NOT NULL REFERENCES documents(id),
        sha256 TEXT NOT NULL, filename TEXT NOT NULL,
        PRIMARY KEY(user_id,dossier_id,attachment_id))""",
)

SCHEMA_3 = (
    "ALTER TABLE documents ADD COLUMN cenm_owner_id INTEGER REFERENCES users(id)",
)


def open_database(data_root: Path, *, factory=sqlite3.Connection):
    path = data_root / "office.sqlite3"
    connection = sqlite3.connect(path, timeout=15, factory=factory)
    connection.row_factory = sqlite3.Row
    try:
        connection.execute("PRAGMA foreign_keys=ON")
        connection.execute("PRAGMA busy_timeout=15000")
        version = connection.execute("PRAGMA user_version").fetchone()[0]
        if version > SCHEMA_VERSION:
            raise RuntimeError("Database thuộc phiên bản app mới hơn; không hạ cấp dữ liệu.")
        if version < SCHEMA_VERSION:
            tables = connection.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall()
            if tables:
                folder = data_root / "backups" / "migrations"
                folder.mkdir(parents=True, exist_ok=True)
                stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
                target = folder / f"schema-{version}-{stamp}-{uuid4().hex[:6]}.sqlite3"
                with closing(sqlite3.connect(target)) as backup:
                    connection.backup(backup)
            with connection:
                connection.execute("BEGIN IMMEDIATE")
                current = connection.execute("PRAGMA user_version").fetchone()[0]
                if current > SCHEMA_VERSION:
                    raise RuntimeError("Database vừa được phiên bản app mới hơn nâng cấp; không hạ cấp dữ liệu.")
                if current < 1:
                    for statement in SCHEMA:
                        connection.execute(statement)
                if current < 2:
                    for statement in SCHEMA_2:
                        connection.execute(statement)
                if current < 3:
                    columns = {row[1] for row in connection.execute("PRAGMA table_info(documents)")}
                    if "cenm_owner_id" not in columns:
                        for statement in SCHEMA_3:
                            connection.execute(statement)
                connection.execute(f"PRAGMA user_version={SCHEMA_VERSION}")
        connection.execute("PRAGMA journal_mode=WAL")
        connection.execute("PRAGMA synchronous=FULL")
        return connection
    except Exception:
        connection.close()
        raise
