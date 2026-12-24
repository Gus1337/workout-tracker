#!/bin/sh
# Writes ios/Config.local.xcconfig from .env.local.
# Usage: ios/configure.sh [path/to/.env.local]
set -eu
cd "$(dirname "$0")"
env="${1:-../.env.local}"
# Also accepts the older NEXT_PUBLIC_ names.
value() { sed -n "s/^\(NEXT_PUBLIC_\)\{0,1\}$1=//p" "$env" | tail -1 | tr -d "\"'\r"; }
# Only the two public values: the secret key must never end up in an app.
host=$(value SUPABASE_URL | sed -e 's|^https://||' -e 's|/*$||') # "//" starts a comment in xcconfig
key=$(value SUPABASE_PUBLISHABLE_KEY)
[ -n "$host" ] && [ -n "$key" ] || { echo "Supabase URL or key missing in $env" >&2; exit 1; }
printf 'SUPABASE_HOST = %s\nSUPABASE_PUBLISHABLE_KEY = %s\n' "$host" "$key" > Config.local.xcconfig
echo "Wrote ios/Config.local.xcconfig"
