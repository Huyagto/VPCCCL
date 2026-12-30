"""Packaged LAN smoke check with disposable data and a loopback HTTPS service."""
from contextlib import closing
from pathlib import Path
import socket
import threading
import time


def run(root):
    import uvicorn
    from ..services.office import Office
    from ..services.shared import SharedOffice
    from .api import OfficeAPI
    from .setup import certificate
    root = Path(root)
    with closing(Office(root / "store")) as office:
        office.add_user("lan-check", "temporary-test-only", "Quản trị")
    ca = certificate(root / "tls", ["127.0.0.1"])
    listener = socket.socket(); listener.bind(("127.0.0.1", 0))
    port = listener.getsockname()[1]
    server = uvicorn.Server(uvicorn.Config(OfficeAPI(root / "store"), host="127.0.0.1", port=port,
        ssl_keyfile=str(root / "tls/server.key"), ssl_certfile=str(root / "tls/server.pem"),
        log_config=None, access_log=False, lifespan="off", loop="asyncio", http="h11"))
    thread = threading.Thread(target=lambda: server.run(sockets=[listener]), daemon=True)
    thread.start()
    a = b = None
    try:
        deadline = time.monotonic()+15
        while not server.started:
            if time.monotonic() > deadline: raise RuntimeError("LAN smoke server did not start")
            time.sleep(.025)
        settings = {"url": f"https://127.0.0.1:{port}", "ca_pem": ca}
        a, b = SharedOffice(root / "client-a", settings), SharedOffice(root / "client-b", settings)
        assert a.login("lan-check", "temporary-test-only") and b.login("lan-check", "temporary-test-only")
        from pypdf import PdfWriter
        pdf = root / "fixture.pdf"
        writer = PdfWriter(); writer.add_blank_page(width=300, height=400); writer.write(pdf); writer.close()
        original = a.import_pdf(pdf)
        identity = a.document_info(original)["id"]
        remote = next(p for p in b.files() if b.document_info(p)["id"] == identity)
        assert b.document(remote).read_bytes() == pdf.read_bytes()
        draft = b.new_draft(remote); draft.apply("rotate", [1])
        saved = b.save_draft(draft)
        assert b.document_info(saved)["version"] == 2 and len(a.files()) == 2
        assert a.document(original).read_bytes() == pdf.read_bytes()
        return ["lan-https", "lan-two-clients", "lan-login", "lan-pdf-shared", "lan-save-version", "lan-original-preserved"]
    finally:
        if a: a.close()
        if b: b.close()
        server.should_exit = True; thread.join(10); listener.close()
