#!/bin/bash
# macOS: double-click to install W4H.
cd "$(dirname "$0")" || exit 1
scripts/w4h.sh install
status=$?
read -r -p "Press Return to close this window. " _
exit $status
