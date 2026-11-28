#!/usr/bin/env bash
set -e
cd "$(dirname "$0")"

# Recreate .venv if missing or copied from another Mac (broken python symlink)
if [ ! -x ".venv/bin/python" ]; then
  rm -rf .venv
  echo "Creating Python virtual environment..."
  python3 -m venv .venv
fi

if ! .venv/bin/python -c "import bleak, bless" >/dev/null 2>&1; then
  echo "Installing Bluetooth LE dependencies (bleak, bless)..."
  .venv/bin/python -m pip install --upgrade pip
  .venv/bin/python -m pip install -r requirements.txt
fi

exec .venv/bin/python ble_app.py "$@"
