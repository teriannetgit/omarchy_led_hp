#!/bin/bash
# Runs all tests: the plugin's JS helpers (node) and the HP helper (bash).
set -euo pipefail
cd "$(dirname "$0")"
node test-lights.js
./test-helper.sh
