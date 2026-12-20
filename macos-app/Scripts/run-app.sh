#!/bin/sh
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
APP_DIR=$("$SCRIPT_DIR/package-app.sh" "${1:-debug}" | tail -n 1)
open "$APP_DIR"
printf 'Opened %s\n' "$APP_DIR"
