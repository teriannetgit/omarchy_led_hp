#!/bin/bash
# Runs all tests: the plugin's JS helpers (node) and both hardware helpers.
set -euo pipefail
cd "$(dirname "$0")"
node test-lights.js
./test-helper.sh
python3 -I test-th80.py
../setup-th80.sh --check
