#!/bin/bash
# Compile, signe et installe mRING dans Applications Personnelles (appelé par DEV/_TOOLS/build_all.sh).
# Version : dernier tag vX.Y.Z (la release suivante la fixe par release.sh <version>). DEV=1 : édition de dev seulement.
set -euo pipefail
cd "$(dirname "$0")"
VERSION="$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//')"
exec scripts/build.sh "${VERSION:-1.0.0}" 1 "$([ -n "${DEV:-}" ] && echo dev || echo local)"
