#!/bin/sh
set -eu

: "${API_BASE_URL:?Set an explicit local API_BASE_URL; no Render fallback is allowed.}"
: "${INTEGRATION_API_BASE_URL:=$API_BASE_URL}"
: "${APP_ENV:?Set APP_ENV=testing before launching an integration run.}"
[ "$APP_ENV" = "testing" ] || { echo "Blocked: APP_ENV must be testing." >&2; exit 78; }
case "$API_BASE_URL" in
  http://localhost:*|https://localhost:*|http://127.0.0.1:*|https://127.0.0.1:*|http://\[::1\]*|https://\[::1\]*) ;;
  *) echo "Blocked: Charter Flutter integration accepts loopback API URLs only." >&2; exit 78 ;;
esac

backend_dir="${BACKEND_DIR:-../BACKEND UBER AVIONES}"
CHARTER_INTEGRATION_STRIPE=mock \
CHARTER_INTEGRATION_DOCUSIGN=mock \
INTEGRATION_API_BASE_URL="$API_BASE_URL" \
  php "$backend_dir/scripts/testing/guard-charter-integration.php"

exec flutter drive \
  --dart-define=INTEGRATION_TEST=true \
  --dart-define=ALLOW_HTTP_API=true \
  --dart-define=API_BASE_URL="$API_BASE_URL" \
  "$@"
