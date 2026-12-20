#!/usr/bin/env bash
# Build command for Cloudflare Workers Builds: bash cloudflare-build.sh
set -euo pipefail

FLUTTER_VERSION="3.44.8"

# .env is gitignored but bundled as an asset, so create it from the build
# variables set in the Cloudflare dashboard. It is downloadable by anyone who
# visits the site: only put public values in it.
: "${SUPABASE_URL:?Add SUPABASE_URL under Build variables and secrets}"
: "${SUPABASE_ANON_KEY:?Add SUPABASE_ANON_KEY under Build variables and secrets}"

# Don't overwrite a developer's own .env if this is run locally.
if [ ! -f .env ]; then
  printf 'SUPABASE_URL=%s\nSUPABASE_ANON_KEY=%s\n' \
    "$SUPABASE_URL" "$SUPABASE_ANON_KEY" > .env
fi

if [ ! -d _flutter ]; then
  git clone https://github.com/flutter/flutter.git --depth 1 -b "$FLUTTER_VERSION" _flutter
fi
export PATH="$PWD/_flutter/bin:$PATH"

flutter config --enable-web
flutter pub get
flutter build web --release
