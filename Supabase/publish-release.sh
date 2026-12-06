#!/bin/sh
# Adds (or updates) a release row in Supabase and publishes it, after checking that the download link works.
#
#   ./publish-release.sh mac     2.0.1 notes.txt https://…/Horizore-2.0.1.pkg  12.0
#   ./publish-release.sh windows 2.0.1 notes.txt https://…/Horizore-2.0.1.exe  10.0.19041
#   add --draft to save the row as unpublished (published = false)
#
# notes.txt: the commits in English, one per line (a leading "- " is removed).
# Table: mac -> releases (min_macos), windows -> releases_windows (min_os).
# The service_role key is never stored in the repo. It is read from $SUPABASE_SERVICE_KEY or from the macOS
# Keychain item "horizore-supabase-service-role" (account "horizore"), saved once with:
#   security add-generic-password -a horizore -s horizore-supabase-service-role -w '<service_role key>' -U
set -e
[ $# -ge 5 ] || { sed -n '2,13p' "$0"; exit 2; }
PLATFORM=$1; VERSION=$2; NOTES=$3; URL=$4; MINOS=$5; DRAFT=${6:-}
SUPABASE_URL=${SUPABASE_URL:-https://aybcyfywjmxyydefturv.supabase.co}
case "$PLATFORM" in
  mac) TABLE=releases; MINCOL=min_macos ;;
  windows) TABLE=releases_windows; MINCOL=min_os ;;
  *) echo "platform must be mac or windows" >&2; exit 2 ;;
esac
KEY=${SUPABASE_SERVICE_KEY:-$(security find-generic-password -a horizore -s horizore-supabase-service-role -w 2>/dev/null || true)}
[ -n "$KEY" ] || { echo "No service_role key: set SUPABASE_SERVICE_KEY or save it in the Keychain (see the top of this file)." >&2; exit 1; }

code=$(curl -sL -o /dev/null -w '%{http_code}' -r 0-99 --max-time 60 "$URL" || true)
case "$code" in 200|206) ;; *) echo "Download link answers $code, not publishing: $URL" >&2; exit 1 ;; esac

PUBLISHED=true; [ "$DRAFT" = "--draft" ] && PUBLISHED=false
BODY=$(mktemp); trap 'rm -f "$BODY"' EXIT
python3 -I - "$VERSION" "$NOTES" "$URL" "$MINCOL" "$MINOS" "$PUBLISHED" > "$BODY" <<'PY'
import json, sys
version, notes_path, url, mincol, minos, published = sys.argv[1:7]
lines = [l.rstrip() for l in open(notes_path, encoding="utf-8")]
lines = [l[2:] if l.startswith("- ") else l for l in lines if l.strip()]
print(json.dumps({"version": version, "notes": "\n".join(lines), "download_url": url,
                  mincol: minos or None, "published": published == "true"}))
PY
OUT=$(mktemp); trap 'rm -f "$BODY" "$OUT"' EXIT
status=$(curl -s -o "$OUT" -w '%{http_code}' -X POST \
  -H "apikey: $KEY" -H "Authorization: Bearer $KEY" -H "Content-Type: application/json" \
  -H "Prefer: resolution=merge-duplicates,return=representation" \
  "$SUPABASE_URL/rest/v1/$TABLE?on_conflict=version" -d @"$BODY")
case "$status" in 200|201) ;; *) echo "Supabase answered $status:" >&2; cat "$OUT" >&2; exit 1 ;; esac
python3 -I - "$OUT" "$TABLE" <<'PY'
import json, sys
for r in json.load(open(sys.argv[1])):
    print(f"{sys.argv[2]}: version {r['version']} published={r['published']} lines={r['notes'].count(chr(10))+1} {r['download_url']}")
PY
