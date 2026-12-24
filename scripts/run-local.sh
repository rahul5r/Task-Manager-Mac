#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="$(cat VERSION | tr -d '[:space:]')"
bash "$ROOT_DIR/scripts/build-dmg.sh" "$VERSION"
open "$ROOT_DIR/dist/Task Manager.app"

