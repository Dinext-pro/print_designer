#!/usr/bin/env bash
# Verify the package and asset build on a disposable v15 Bench.
set -euo pipefail

source_dir="$PWD"
scratch="$(mktemp -d "${RUNNER_TEMP:?}/print-designer.XXXXXX")"
frappe_ref=7782aef8565f864ae21b641d42ed994b26a7749a
site=print-designer-ci.test

git init -q "$scratch/frappe"
git -C "$scratch/frappe" fetch -q --depth 1 --no-tags \
  https://github.com/Dinext-pro/dinext_platform.git "$frappe_ref"
git -C "$scratch/frappe" checkout -q -b ci-input FETCH_HEAD
test "$(git -C "$scratch/frappe" rev-parse HEAD)" = "$frappe_ref"

bench init "$scratch/bench" --frappe-path "$scratch/frappe" --frappe-branch ci-input \
  --skip-assets --skip-redis-config-generation --python "$(command -v python3)"
cd "$scratch/bench"
bench set-config --global db_host 127.0.0.1
bench set-config --global redis_cache redis://127.0.0.1:6379/0
bench set-config --global redis_queue redis://127.0.0.1:6379/1
bench set-config --global redis_socketio redis://127.0.0.1:6379/2
bench set-config --global mute_emails 1

bench get-app --skip-assets print_designer "$source_dir"
yarn --cwd apps/print_designer install --frozen-lockfile --non-interactive
bench new-site "$site" --no-mariadb-socket --mariadb-root-password ci \
  --admin-password ci-fixture
bench --site "$site" install-app print_designer
bench --site "$site" migrate
bench build --app print_designer --production
bench --site "$site" execute frappe.get_installed_apps > installed-apps.json

python3 - <<'PY'
import json
from pathlib import Path

installed = json.loads(Path("installed-apps.json").read_text())
if "print_designer" not in installed:
    raise SystemExit("Print Designer was not installed")
assets = json.loads(Path("sites/assets/assets.json").read_text())
for name in ("print_designer.bundle.js", "print_designer.bundle.css"):
    path = assets.get(name)
    if not path or not (Path("sites") / path.lstrip("/")).is_file():
        raise SystemExit(f"Missing compiled asset: {name}")
print("Print Designer installed and compiled on Frappe v15")
PY
