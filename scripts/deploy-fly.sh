#!/usr/bin/env bash
# Deploy PharmaTrack Pro to Fly.io: the API (backend/) and the web app (frontend/).
#
#   scripts/deploy-fly.sh            # deploy both
#   scripts/deploy-fly.sh api|web    # deploy one
#
# Reads server secrets from backend/.env and PUBLIC build values from
# frontend/.env.local. Secrets go to Fly's secret store; nothing is printed.
# Override app names with API_APP=… WEB_APP=…, region with REGION=… (default sin, Singapore — nearest Fly region to India).
set -euo pipefail
cd "$(dirname "$0")/.."

API_APP="${API_APP:-pharmatrack-pro-api}"
WEB_APP="${WEB_APP:-pharmatrack-pro-web}"
REGION="${REGION:-sin}"
API_URL="https://${API_APP}.fly.dev"
WEB_URL="https://${WEB_APP}.fly.dev"
TARGET="${1:-all}"

command -v flyctl >/dev/null || { echo "Install flyctl: https://fly.io/docs/flyctl/install/"; exit 1; }
flyctl auth whoami >/dev/null || { echo "Run: flyctl auth login"; exit 1; }
[[ -f backend/.env ]] || { echo "backend/.env is missing (copy backend/.env.example)"; exit 1; }
[[ -f frontend/.env.local ]] || { echo "frontend/.env.local is missing (copy frontend/.env.example)"; exit 1; }

# Read one KEY from an env file without sourcing it (values may contain shell characters).
envval() { { grep -E "^$2=" "$1" || true; } | tail -1 | cut -d= -f2- | sed -E 's/^"(.*)"$/\1/'; }
placeholder() { [[ -z "$1" || "$1" =~ (dummy|your-|placeholder|changeme) ]]; }

ensure_app() {
  if ! flyctl status --app "$1" >/dev/null 2>&1; then
    echo "Creating Fly app $1…"
    flyctl apps create "$1" >/dev/null
  fi
}

deploy_api() {
  for k in SUPABASE_URL SUPABASE_ANON_KEY; do
    placeholder "$(envval backend/.env "$k")" && { echo "Set $k in backend/.env first."; exit 1; }
  done
  local service
  service="$(envval backend/.env SUPABASE_SERVICE_ROLE_KEY)"
  if placeholder "$service"; then
    # The backend treats a placeholder as "not configured": everything works except
    # creating staff logins with a temporary password (email invites still work).
    echo "Note: no SUPABASE_SERVICE_ROLE_KEY in backend/.env — staff temporary passwords will be disabled."
    service="not-configured-placeholder"
  fi
  ensure_app "$API_APP"
  echo "Setting API secrets (values not shown)…"
  {
    for k in SUPABASE_URL SUPABASE_ANON_KEY GEMINI_API_KEY GROQ_API_KEY ANTHROPIC_API_KEY AI_PROVIDER AI_API_KEY AI_BASE_URL AI_MODEL AI_VISION_MODEL AI_DAILY_LIMIT_PER_PHARMACY; do
      v="$(envval backend/.env "$k")"
      [[ -n "$v" ]] && printf '%s=%s\n' "$k" "$v"
    done
    printf 'SUPABASE_SERVICE_ROLE_KEY=%s\n' "$service"
    printf 'FRONTEND_URL=%s\n' "${FRONTEND_URL:-$WEB_URL}"
  } | flyctl secrets import --app "$API_APP" --stage >/dev/null
  (cd backend && flyctl deploy --app "$API_APP" --primary-region "$REGION" --ha=false --remote-only)
  echo "API: $API_URL/api/health"
}

deploy_web() {
  local url key
  url="$(envval frontend/.env.local VITE_SUPABASE_URL)"
  key="$(envval frontend/.env.local VITE_SUPABASE_ANON_KEY)"
  placeholder "$url" && { echo "Set VITE_SUPABASE_URL in frontend/.env.local first."; exit 1; }
  placeholder "$key" && { echo "Set VITE_SUPABASE_ANON_KEY in frontend/.env.local first."; exit 1; }
  ensure_app "$WEB_APP"
  (cd frontend && flyctl deploy --app "$WEB_APP" --primary-region "$REGION" --ha=false --remote-only \
    --build-arg VITE_SUPABASE_URL="$url" \
    --build-arg VITE_SUPABASE_ANON_KEY="$key" \
    --build-arg VITE_API_URL="$API_URL/api" \
    --build-arg VITE_COMPANY_NAME="$(envval frontend/.env.local VITE_COMPANY_NAME)" \
    --build-arg VITE_CONTACT_EMAIL="$(envval frontend/.env.local VITE_CONTACT_EMAIL)")
  echo "Web: $WEB_URL"
}

case "$TARGET" in
  api) deploy_api ;;
  web) deploy_web ;;
  all) deploy_api; deploy_web ;;
  *) echo "Usage: $0 [all|api|web]"; exit 1 ;;
esac

cat <<NOTE

Done. One-time step in Supabase → Authentication → URL Configuration:
  Site URL:      $WEB_URL
  Redirect URLs: $WEB_URL/**
(so sign-up confirmation and password-reset emails link to the live site).
NOTE
