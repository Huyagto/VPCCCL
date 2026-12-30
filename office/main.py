"""Launch VPCC Office from source or its standalone Windows executable."""
import sys
from vpcc_office.app import main

if __name__ == "__main__":
    if "--serve" in sys.argv or "--prepare-shared" in sys.argv:
        from vpcc_office.server.__main__ import main as server_main
        raise SystemExit(server_main(sys.argv[1:]))
    if "--self-test" in sys.argv:
        from vpcc_office.release_check import run
        raise SystemExit(run(sys.argv[1:]))
    raise SystemExit(main())
