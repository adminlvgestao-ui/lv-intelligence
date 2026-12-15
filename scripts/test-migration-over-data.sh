#!/usr/bin/env bash
# Prova que uma migração NOVA aplicada sobre um banco COM DADOS não altera nem apaga nada.
# Pré-requisito (feito pelo CI): a migração 20260101000004 foi movida para /tmp/migracoes-pendentes
# ANTES de 'supabase start', de modo que o banco subiu só com 0001–0003.
# Não é destrutivo (só insere dados de teste e aplica a migração pendente); opera apenas no contêiner local.
set -euo pipefail
C="supabase_db_lv-intelligence"
PENDING="${PENDING_DIR:-/tmp/migracoes-pendentes}"
die() { echo "RECUSADO: $*" >&2; exit 2; }

[ "$(docker inspect -f '{{.State.Running}}' "$C" 2>/dev/null || true)" = "true" ] || die "contêiner local $C não está em execução."
docker inspect -f '{{.Config.Image}}' "$C" | grep -q 'supabase/postgres' || die "imagem inesperada."
ls "$PENDING"/20260101000004_*.sql >/dev/null 2>&1 || die "migração pendente não encontrada em $PENDING."
q() { docker exec -i "$C" psql -U postgres -d postgres -v ON_ERROR_STOP=1 -X -A -t "$@"; }

[ "$(q -c "select count(*) from pg_indexes where indexname = 'profiles_one_active_owner_per_org'")" = "0" ] \
  || die "a migração 0004 já estava aplicada; o teste perderia o sentido."

fp() {
  for t in organizations profiles clients properties projects inspections files audit_log; do
    echo "$t|$(q -c "select count(*) || ':' || coalesce(md5(string_agg(x::text, '|' order by x::text)), 'vazio') from public.$t x")"
  done
}

echo "== Dados existentes antes da nova migração =="
q <<'SQL'
insert into public.organizations (id, name) values ('f0000000-0000-0000-0000-000000009901', 'Org Migração') on conflict do nothing;
insert into public.clients (id, organization_id, name, document) values ('f0000000-0000-0000-0000-000000009902', 'f0000000-0000-0000-0000-000000009901', 'Cliente Migração', '00.000.000/0001-00') on conflict do nothing;
SQL
BEFORE="$(fp)"; echo "$BEFORE"
[ "$(q -c 'select count(*) from public.profiles')" -ge 1 ] || { echo "ERRO: esperava o administrador provisionado antes."; exit 1; }

echo "== Aplicando a migração pendente (0004) =="
mv "$PENDING"/20260101000004_*.sql supabase/migrations/
supabase db push --local --yes

AFTER="$(fp)"
[ "$BEFORE" = "$AFTER" ] || { echo "ERRO: a migração alterou dados existentes."; diff <(echo "$BEFORE") <(echo "$AFTER") || true; exit 1; }
[ "$(q -c "select count(*) from pg_indexes where indexname = 'profiles_one_active_owner_per_org'")" = "1" ] \
  || { echo "ERRO: a migração não criou o índice esperado."; exit 1; }

echo "== Reaplicar não deve mudar nada =="
supabase db push --local --yes
[ "$(fp)" = "$BEFORE" ] || { echo "ERRO: reaplicar alterou dados."; exit 1; }
echo "OK: migração nova aplicada sobre dados existentes sem alterá-los; índice criado; reaplicação é inócua."
