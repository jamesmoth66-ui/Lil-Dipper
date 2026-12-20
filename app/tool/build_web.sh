#!/usr/bin/env bash
# Builds the web app (iPhone home-screen version) into build/web, ready to
# upload to Cloudflare Pages. Reads the server address and keys from the
# git-ignored .env.supabase.json (SUPABASE_URL, SUPABASE_ANON_KEY,
# WEB_PUSH_PUBLIC_KEY) and writes Cloudflare's _headers file with a strict
# Content-Security-Policy that only allows that Supabase project.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=.env.supabase.json
[ -f "$CONFIG" ] || { echo "Missing $CONFIG (see supabase/README.md)"; exit 1; }
SUPABASE_URL=$(python -c "import json,sys;print(json.load(open(sys.argv[1]))['SUPABASE_URL'])" "$CONFIG")

# Everything passed to --dart-define ends up in public JavaScript, so pass
# only the three public values, whatever else the file may hold.
DEFINES=()
for k in SUPABASE_URL SUPABASE_ANON_KEY WEB_PUSH_PUBLIC_KEY; do
  v=$(python -c "import json,sys;print(json.load(open(sys.argv[1])).get(sys.argv[2],''))" "$CONFIG" "$k")
  [ -n "$v" ] || { echo "$k missing from $CONFIG"; exit 1; }
  DEFINES+=("--dart-define=$k=$v")
done

# --no-web-resources-cdn: serve CanvasKit from our own domain, not Google's CDN.
flutter build web --release --no-web-resources-cdn --no-wasm-dry-run "${DEFINES[@]}"

cat > build/web/_headers <<HEADERS
/*
  Content-Security-Policy: default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; font-src 'self'; connect-src 'self' ${SUPABASE_URL}; worker-src 'self' blob:; manifest-src 'self'; object-src 'none'; base-uri 'self'; form-action 'none'; frame-ancestors 'none'
  X-Content-Type-Options: nosniff
  Referrer-Policy: no-referrer
  Permissions-Policy: camera=(), microphone=(), geolocation=(), interest-cohort=()
  Strict-Transport-Security: max-age=31536000
  Cross-Origin-Opener-Policy: same-origin
/sw.js
  Cache-Control: no-cache
/flutter_bootstrap.js
  Cache-Control: no-cache
/index.html
  Cache-Control: no-cache
HEADERS
# Stamp the service worker with this build's id (a hash of the app files),
# so phones save each new version once and then open it without downloading.
python - <<'PY'
import hashlib, pathlib
web = pathlib.Path('build/web')
h = hashlib.sha256()
for name in ['main.dart.js', 'flutter_bootstrap.js', 'index.html', 'sqlite3mc.wasm', 'manifest.json']:
    h.update((web / name).read_bytes())
for f in sorted((web / 'canvaskit').rglob('*')):
    if f.is_file():
        h.update(f.read_bytes())
sw = web / 'sw.js'
text = sw.read_text(encoding='utf-8')
assert "'__BUILD__'" in text, 'sw.js build placeholder missing'
sw.write_text(text.replace("'__BUILD__'", "'" + h.hexdigest()[:16] + "'"), encoding='utf-8')
PY

echo "Built build/web (with _headers)."
