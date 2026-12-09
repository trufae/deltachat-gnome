#!/bin/sh
set -e

[ -z "${DESTDIR:-}" ] || exit 0
if command -v update-mime-database >/dev/null 2>&1; then
    update-mime-database "$1/mime"
fi
if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$1/applications"
fi
