#!/usr/bin/env bash
# Builds the web app on a host that doesn't have Flutter, such as Render.
set -euo pipefail
: "${API_URL:?Set API_URL to the address of the API}"
sdk=$(mktemp -d)
git clone --quiet --depth 1 --branch 3.27.4 https://github.com/flutter/flutter.git "$sdk"
"$sdk/bin/flutter" build web --release --dart-define="API_URL=$API_URL"
