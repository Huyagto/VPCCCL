import argparse
from pathlib import Path


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--serve", action="store_true")
    parser.add_argument("--prepare-shared", action="store_true")
    parser.add_argument("--folder", required=True)
    parser.add_argument("--source")
    parser.add_argument("--legacy-root")
    parser.add_argument("--share-path")
    parser.add_argument("--host")
    parser.add_argument("--port", type=int, default=8765)
    args = parser.parse_args(argv)
    from .setup import local_directory, prepare
    folder = local_directory(args.folder)
    if args.prepare_shared:
        if not args.source: parser.error("--source is required when preparing the shared store")
        prepare(folder, args.source, host=args.host, port=args.port, legacy_root=args.legacy_root, share_path=args.share_path)
        return 0
    if not args.serve: parser.error("Choose --serve or --prepare-shared")
    root = folder / "VPCCOffice-data"
    if not (root / "office.sqlite3").is_file(): raise ValueError("Chưa chuẩn bị kho chung.")
    from PySide6.QtCore import QCoreApplication, QLockFile
    application = QCoreApplication.instance() or QCoreApplication([])
    lock = QLockFile(str(root / "server.lock")); lock.setStaleLockTime(0)
    if not lock.tryLock(0): raise ValueError("Dịch vụ dữ liệu đã chạy.")
    try:
        from .api import OfficeAPI
        import uvicorn
        uvicorn.run(OfficeAPI(root), host="0.0.0.0", port=args.port, ssl_keyfile=str(root / "tls/server.key"),
                    ssl_certfile=str(root / "tls/server.pem"), lifespan="off", loop="asyncio", http="h11",
                    access_log=False, log_config=None, proxy_headers=False, limit_concurrency=32, timeout_keep_alive=5)
    finally:
        lock.unlock()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
