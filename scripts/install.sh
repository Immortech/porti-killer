#!/bin/bash
set -euo pipefail

if [[ $# -gt 1 ]]; then
    echo "Usage: $0 [applications-directory]" >&2
    exit 2
fi

script_dir=$(cd "$(dirname "$0")" && pwd -P)
applications_dir=${1:-"$HOME/Applications"}
"$script_dir/build-app.sh" "$applications_dir"
applications_dir=$(cd "$applications_dir" && pwd -P)
printf 'Open Porti Killer with:\n  open %q\n' "$applications_dir/Porti Killer.app"
