"""Locate private-overlay files from Python, in the order scripts/lib/CapabilityGraph.ps1 uses.

AGENTHUB_OVERLAY=off selects the public tree only, AGENTHUB_OVERLAY=<dir> names the overlay,
otherwise <checkout>/overlays/personal (also the primary checkout's, for a linked worktree) and
then an ``agenthub-private`` clone beside the checkout.
"""
from __future__ import annotations

import os
from pathlib import Path


def _primary_checkout(repo_root: Path) -> Path | None:
    dot_git = repo_root / ".git"
    try:
        if not dot_git.is_file():
            return None
        line = dot_git.read_text(encoding="utf-8").strip()
        if not line.startswith("gitdir:"):
            return None
        git_dir = (repo_root / line.split(":", 1)[1].strip()).resolve()
        common = (git_dir / (git_dir / "commondir").read_text(encoding="utf-8").strip()).resolve()
    except OSError:
        return None
    return common.parent if common.name == ".git" else None


def overlay_root(repo_root: Path) -> Path | None:
    explicit = os.environ.get("AGENTHUB_OVERLAY", "").strip()
    if explicit.lower() == "off":
        return None
    if explicit:
        root = Path(explicit).resolve()
        if not root.is_dir():
            raise RuntimeError(f"AGENTHUB_OVERLAY is '{root}' but that directory does not exist")
        return root
    repo_root = Path(repo_root).resolve()
    primary = _primary_checkout(repo_root)
    anchors = [repo_root, *([primary] if primary and primary != repo_root else [])]
    for anchor in anchors:
        candidate = anchor / "overlays" / "personal"
        if candidate.is_dir():
            return candidate
    for anchor in anchors:
        candidate = anchor.parent / "agenthub-private"
        if (candidate / "overlay.json").is_file():
            return candidate
    return None


def overlay_file(repo_root: Path, name: str) -> Path | None:
    """The overlay's privacy/<name>, or None when there is no overlay or it holds no such file."""
    root = overlay_root(repo_root)
    if root is None:
        return None
    path = root / "privacy" / name
    return path if path.is_file() else None
