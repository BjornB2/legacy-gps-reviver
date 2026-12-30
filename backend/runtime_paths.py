"""Relocatable native runtime lookup; never selects another architecture.
SPDX-License-Identifier: GPL-2.0-or-later
"""
import os
from pathlib import Path
import platform

TOOLS = {'java': 'java/bin/java', 'osmium': 'osmium/bin/osmium'}


def bundled_tool(name, resources=None, architecture=None):
    """Return an executable inside this runtime's Resources, or None.

    platform.machine() reflects the running Python process (including Rosetta),
    rather than guessing from the physical host. Test arguments do not persist.
    """
    relative = TOOLS[name]
    architecture = platform.machine() if architecture is None else architecture
    if architecture not in ('arm64', 'x86_64'):
        return None
    resources = Path(__file__).resolve().parent.parent if resources is None else Path(resources)
    candidate = resources / 'runtimes' / architecture / relative
    if candidate.is_file() and os.access(candidate, os.X_OK):
        return str(candidate)
    return None
