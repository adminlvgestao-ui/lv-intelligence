#!/usr/bin/env bash
# Testa o provisionamento do administrador e a ausência de cadastro público (ambiente local do Supabase).
set -euo pipefail

eval "$(supabase status -o env)"
KEY="${SERVICE_ROLE_KEY:-${SECRET_KEY:-}}"
ANON="${ANON_KEY:-${PUBLISHABLE_KEY:-}}"
[ -n "${API_URL:-}" ] && [ -n "$KEY" ] && [ -n "$ANON" ] || { echo "ERRO: não obtive URL/chaves do Supabase local."; exit 1; }

export SUPABASE_URL="$API_URL" SUPABASE_SERVICE_ROLE_KEY="$KEY" ADMIN_EMAIL="adminlvgestao@gmail.com"

echo "== 1ª execução do provisionamento =="
node scripts/provision-admin.mjs
echo "== 2ª execução (idempotência) =="
node scripts/provision-admin.mjs

echo "== Cadastro público deve estar DESABILITADO =="
STATUS=$(curl -s -o /tmp/signup.out -w "%{http_code}" -X POST "$API_URL/auth/v1/signup" \
  -H "apikey: $ANON" -H "Content-Type: application/json" \
  -d '{"email":"intruso@teste.local","password":"SenhaForte#12345"}')
echo "HTTP $STATUS"
if [ "$STATUS" -lt 400 ] || [ "$STATUS" -ge 500 ]; then
  echo "ERRO: o cadastro público NÃO está bloqueado."; cat /tmp/signup.out; exit 1
fi

echo "== Segundo administrador deve ser recusado =="
if ADMIN_EMAIL="outro@teste.local" node scripts/provision-admin.mjs; then
  echo "ERRO: um segundo administrador foi criado."; exit 1
fi
LEFTOVER="$(docker exec -i supabase_db_lv-intelligence psql -U postgres -d postgres -tA -c "select count(*) from auth.users where email = 'outro@teste.local'")"
if [ "$LEFTOVER" != "0" ]; then
  echo "ERRO: o provisionamento recusado deixou uma conta convidada para trás."; exit 1
fi
echo "OK: provisionamento, idempotência, cadastro público bloqueado, segundo administrador recusado SEM deixar conta convidada."
