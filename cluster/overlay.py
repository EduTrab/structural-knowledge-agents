"""Sparse Apptainer overlay files for running a task on its read-only SIF image."""
from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
import uuid
from pathlib import Path


def create_overlay(executable: str = "apptainer", size_mb: int = 8192, prefix: str = "minisweagent") -> Path:
    """Create an empty sparse overlay image in TMPDIR (the job directory) and return its path.

    mkfs needs a node-local temporary directory: on the parallel file system the fakeroot
    ownership of the overlay's upper dir is wrong. That directory is tiny and removed at once.
    """
    ov = Path(tempfile.gettempdir()) / f"{prefix}-{uuid.uuid4().hex[:8]}.img"
    work = tempfile.mkdtemp(dir="/tmp", prefix="nca-ov-")
    try:
        subprocess.run([executable, "overlay", "create", "--fakeroot", "--sparse",
                        "--size", str(size_mb), str(ov)], check=True, capture_output=True,
                       env={**os.environ, "TMPDIR": work})
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return ov
