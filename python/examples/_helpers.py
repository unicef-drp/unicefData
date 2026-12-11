"""Helpers shared by the examples in this folder.

Importing this module does two things before any example runs:

* it puts this repository's ``python/`` folder first on ``sys.path``, so the
  examples use the package from this repository, never a copy installed
  elsewhere;
* it points ``UNICEF_METADATA_HOME`` at a folder outside the repository when
  it is not already set, so a metadata sync never writes into the
  repository (dev #233: by default the package syncs into ``./metadata``).

``save_csv(df, name)`` writes the data behind a step to
``validation/data/python/<name>.csv``, the file that
``scripts/compare_examples.py`` compares with the R and Stata examples.
"""
import os
import sys
import tempfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
DATA_DIR = REPO_ROOT / "validation" / "data" / "python"

_python_dir = str(REPO_ROOT / "python")
if _python_dir in sys.path:
    sys.path.remove(_python_dir)
sys.path.insert(0, _python_dir)

os.environ.setdefault(
    "UNICEF_METADATA_HOME",
    str(Path(tempfile.gettempdir()) / "unicefdata-examples-metadata"),
)


def save_csv(df, name):
    """Write ``df`` to validation/data/python/<name>.csv and say so."""
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    path = DATA_DIR / f"{name}.csv"
    df.to_csv(path, index=False)
    print(f"Saved {len(df)} rows to validation/data/python/{name}.csv")
    return path
