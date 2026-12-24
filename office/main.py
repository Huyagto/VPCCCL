"""Launch VPCC Office from source or its standalone Windows executable."""
import sys
from vpcc_office.app import main

if __name__ == "__main__":
    if "--self-test" in sys.argv:
        from vpcc_office.release_check import run
        raise SystemExit(run(sys.argv[1:]))
    raise SystemExit(main())
