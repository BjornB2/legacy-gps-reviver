#!/bin/zsh
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
project=${0:A:h:h}
if [[ -x "$project/.venv/bin/python" ]]; then
    python="$project/.venv/bin/python"
else
    python=$(command -v python3)
fi
exec "$python" "$project/scripts/assemble-release.py" "$@"
