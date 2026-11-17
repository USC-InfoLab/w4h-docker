"""Build-time check: every preloaded notebook's pip-install cell must be guarded.

The package is already installed in the image and there is no pyproject.toml
next to the notebook, so an unguarded `pip install -e` cell fails on first run.
The fix belongs in each contribution repo (try: import ... except ImportError);
this script only fails the build when a checked-out ref lacks it. Only code-cell
sources are read, so markdown or saved outputs cannot satisfy the check.

ponytail: substring heuristic. A code cell that mentions "pip" (even "pipeline")
must also contain "except ImportError". Parse the cell with ast if that misfires.
"""
import json
import sys

bad = []
for path in sys.argv[1:]:
    with open(path) as f:
        cells = json.load(f)["cells"]
    for c in cells:
        src = "".join(c["source"])
        if c["cell_type"] == "code" and "pip" in src and "except ImportError" not in src:
            bad.append(path)
            break

if bad:
    sys.exit(
        "Unguarded pip-install cell in: " + ", ".join(bad) + ". Check out a contribution ref "
        "whose install cell is wrapped in try/except ImportError (for w4h-fitbit-wear-compliance: "
        "a ref that includes fix/notebook-install-guard)."
    )
