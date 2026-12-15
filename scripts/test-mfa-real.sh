#!/usr/bin/env bash
# Executa o teste do fluxo real de MFA contra o Supabase LOCAL.
set -euo pipefail
eval "$(supabase status -o env)"
export SUPABASE_URL="${API_URL:-}"
export SUPABASE_ANON_KEY="${ANON_KEY:-${PUBLISHABLE_KEY:-}}"
export SUPABASE_SERVICE_ROLE_KEY="${SERVICE_ROLE_KEY:-${SECRET_KEY:-}}"
node scripts/test-mfa-real.mjs
