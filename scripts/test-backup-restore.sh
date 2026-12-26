#!/usr/bin/env bash
# =============================================================================
# TESTE DESTRUTIVO de backup e restauração — SOMENTE para o Supabase LOCAL e DESCARTÁVEL.
#
# Simula a PERDA COMPLETA de: schema "public", schema "private", políticas do Storage,
# buckets e arquivos físicos. Depois restaura e compara o estado ANTES x DEPOIS.
# Só declara sucesso se os TRÊS componentes passarem:
#   [1] BANCO     — public + private (dados, funções, políticas, gatilhos, privilégios, índices,
#                   restrições, tipos) e as políticas do Storage (storage.objects)
#   [2] METADADOS — configuração dos buckets e registros de TODOS os objetos (bucket, caminho,
#                   tamanho, tipo, cacheControl) + coerência com public.files
#   [3] CONTEÚDO  — bytes reais de TODOS os arquivos (SHA-256: original -> backup -> restaurado)
#
# FORA DE ESCOPO (ver docs/BACKUP.md): schema auth (usuários e fatores de 2FA), papéis e extensões
# da plataforma, histórico de migrações e user_metadata dos objetos.
#
# Para autorizar: LV_CONFIRMA_DESTRUICAO_LOCAL=SIM-APAGAR-BANCO-LOCAL-DESCARTAVEL
# =============================================================================
set -euo pipefail

FRASE="SIM-APAGAR-BANCO-LOCAL-DESCARTAVEL"
PROJECT_ID="lv-intelligence"            # fixo: não aceita sobrescrita
C="supabase_db_${PROJECT_ID}"
BUCKET="project-files"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/lv-backup.XXXXXX")"
SEED_ORG1="f0000000-0000-0000-0000-0000000000aa"
SEED_ORG2="f0000000-0000-0000-0000-0000000000ab"
US=$'\x1f'                               # separador de campos (nomes de arquivo podem ter '|')

die() { echo "RECUSADO: $*" >&2; exit 2; }

# >>> funções puras (testadas isoladamente em tests/node/backup-estatico.test.mjs)
urlenc() { python3 -c 'import sys,urllib.parse;sys.stdout.write(urllib.parse.quote(sys.argv[1],safe="/"))' "$1"; }
# Lê a saída de "pg_restore -l" (stdin). Conjunto "schema.nome" das entradas do tipo $1.
# (linhas "TABLE DATA <schema> <tabela>" têm $5=="DATA" e não são a definição da tabela)
toc_set() { awk -v t="$1" '$4==t && $5!="DATA" {print $5"."$6}' | sed 's/(.*//' | sort -u; }
toc_count() { awk -v t="$1" '$4==t && $5!="DATA"' | wc -l | tr -d ' '; }
# Lê o JSON de buckets exportado e imprime um corpo JSON por bucket (para recriação pela API).
bucket_bodies() {
  python3 -c '
import json, sys
for b in json.load(open(sys.argv[1])):
    keys = ("id", "name", "public", "file_size_limit", "allowed_mime_types")
    print(json.dumps({k: b[k] for k in keys if b.get(k) is not None}))
' "$1"
}
# <<< funções puras

# ----------------------------- TRAVAS DE SEGURANÇA ----------------------------
[ "${LV_CONFIRMA_DESTRUICAO_LOCAL:-}" = "$FRASE" ] \
  || die "operação destrutiva. Ela apaga os schemas public e private, as políticas, os buckets e os arquivos do Storage do banco LOCAL. Para autorizar, defina LV_CONFIRMA_DESTRUICAO_LOCAL=$FRASE"

for v in DATABASE_URL SUPABASE_DB_URL POSTGRES_URL POSTGRES_URL_NON_POOLING PGHOST PGHOSTADDR; do
  [ -z "${!v:-}" ] || die "a variável $v está definida; este script nunca usa conexões externas e recusa rodar assim."
done

command -v docker >/dev/null 2>&1 || die "docker não encontrado (o teste só opera no contêiner do Supabase local)."
command -v supabase >/dev/null 2>&1 || die "CLI do Supabase não encontrada."
command -v curl >/dev/null 2>&1 || die "curl não encontrado."
command -v python3 >/dev/null 2>&1 || die "python3 não encontrado."

[ "$(docker inspect -f '{{.State.Running}}' "$C" 2>/dev/null || true)" = "true" ] \
  || die "contêiner $C não está em execução (suba o Supabase local com 'supabase start')."
docker inspect -f '{{.Config.Image}}' "$C" | grep -q 'supabase/postgres' \
  || die "o contêiner $C não usa a imagem supabase/postgres."

if [ "${CI:-}" != "true" ]; then
  [ -t 0 ] || die "fora do CI é exigida confirmação digitada em terminal interativo."
  read -r -p "Digite APAGAR-LOCAL para confirmar a destruição do banco LOCAL descartável: " TYPED
  [ "$TYPED" = "APAGAR-LOCAL" ] || die "confirmação digitada incorreta."
fi

eval "$(supabase status -o env)"
KEY="${SERVICE_ROLE_KEY:-${SECRET_KEY:-}}"
[ -n "${API_URL:-}" ] && [ -n "$KEY" ] || die "não consegui obter URL/chave do Supabase local."
case "$API_URL" in http://127.0.0.1:*|http://localhost:*) ;; *) die "API_URL ($API_URL) não é local.";; esac

q()  { docker exec -i "$C" psql -U postgres -d postgres -v ON_ERROR_STOP=1 -X -A -t "$@"; }
# Superusuário local: usado SOMENTE para restaurar dono/privilégios de schema e privilégios padrão.
qa() { docker exec -i "$C" psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -X -A -t "$@"; }

assert_local_disposable() {
  [ "$(docker inspect -f '{{.State.Running}}' "$C")" = "true" ] || die "contêiner local sumiu."
  [ "$(q -c "select count(*) from supabase_migrations.schema_migrations where version = '20260101000001'")" = "1" ] \
    || die "o banco não parece ser o banco de desenvolvimento deste projeto."
  # Descartável: nenhum dado de negócio além do que este teste cria.
  local extra
  extra="$(q -c "select (select count(*) from public.clients where id::text not like 'f0000000-%')
                      + (select count(*) from public.properties where id::text not like 'f0000000-%')
                      + (select count(*) from public.projects where id::text not like 'f0000000-%')
                      + (select count(*) from public.inspections where id::text not like 'f0000000-%')
                      + (select count(*) from public.files where id::text not like 'f0000000-%')" 2>/dev/null || echo 0)"
  [ "$extra" = "0" ] || die "o banco local contém $extra registros de negócio que NÃO são do teste. Não é descartável."
  # O escopo agora abrange TODO o Storage: só pode haver o bucket do projeto e objetos do teste.
  local xobj xbkt
  xobj="$(q -c "select count(*) from storage.objects where split_part(name, '/', 1) not like 'f0000000-%'" 2>/dev/null || echo 0)"
  xbkt="$(q -c "select count(*) from storage.buckets where id <> '$BUCKET'" 2>/dev/null || echo 0)"
  [ "$xobj" = "0" ] || die "o Storage local contém $xobj objeto(s) que NÃO são do teste. Não é descartável."
  [ "$xbkt" = "0" ] || die "o Storage local contém $xbkt bucket(s) além de $BUCKET. Não é descartável."
}
assert_local_disposable

on_error() {
  echo "" >&2
  echo "FALHA durante o teste destrutivo. O banco LOCAL pode estar em estado inconsistente." >&2
  echo "Recupere com: supabase db reset   (arquivos de apoio: $WORK)" >&2
}
trap on_error ERR

# ------------------------------- API do Storage -------------------------------
api_put() { # bucket nome mime arquivo [cache-control]
  local args=(-H "Content-Type: $3")
  [ -z "${5:-}" ] || args+=(-H "Cache-Control: $5")
  curl -sS -f -X POST "$API_URL/storage/v1/object/$1/$(urlenc "$2")" -H "apikey: $KEY" -H "Authorization: Bearer $KEY" \
    -H "x-upsert: true" "${args[@]}" --data-binary @"$4" >/dev/null
}
api_get()  { curl -sS -f "$API_URL/storage/v1/object/authenticated/$1/$(urlenc "$2")" -H "apikey: $KEY" -H "Authorization: Bearer $KEY" -o "$3"; }
api_code() { curl -sS -o /dev/null -w '%{http_code}' "$API_URL/storage/v1/object/authenticated/$1/$(urlenc "$2")" -H "apikey: $KEY" -H "Authorization: Bearer $KEY"; }
api_del()  { curl -sS -f -X DELETE "$API_URL/storage/v1/object/$1/$(urlenc "$2")" -H "apikey: $KEY" -H "Authorization: Bearer $KEY" >/dev/null; }
api_bucket_del()    { curl -sS -f -X DELETE "$API_URL/storage/v1/bucket/$1" -H "apikey: $KEY" -H "Authorization: Bearer $KEY" >/dev/null; }
api_bucket_create() { curl -sS -f -X POST "$API_URL/storage/v1/bucket" -H "apikey: $KEY" -H "Authorization: Bearer $KEY" -H "Content-Type: application/json" -d "$1" >/dev/null; }

# --------------------------- Impressões digitais (antes x depois) --------------
data_fp() {
  local t
  for t in $(q -c "select tablename from pg_tables where schemaname = 'public' order by 1"); do
    echo "dados:$t|$(q -c "select count(*) || ':' || coalesce(md5(string_agg(x::text, '|' order by x::text)), 'vazio') from public.$t x")"
  done
  echo "dados:_sequencias|$(q -c "select coalesce(md5(string_agg(sequencename || ':' || coalesce(last_value::text, 'null'), ',' order by sequencename)), 'vazio') from pg_sequences where schemaname = 'public'")"
}

struct_fp() {
  q <<'SQL'
select 'functions' as s, coalesce(md5(string_agg(n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')|' || p.prosecdef::text || '|' || coalesce(p.proconfig::text, '') || '|' || p.proowner::regrole::text || '|' || pg_get_functiondef(p.oid), E'\n' order by n.nspname, p.proname, pg_get_function_identity_arguments(p.oid))), 'vazio') as h
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public', 'private') and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'function_acl', coalesce(md5(string_agg(n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')|' ||
    coalesce((select string_agg(coalesce(r.rolname, 'PUBLIC') || ':' || a.privilege_type, ',' order by coalesce(r.rolname, 'PUBLIC'), a.privilege_type)
              from aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a left join pg_roles r on r.oid = a.grantee), ''),
    E'\n' order by n.nspname, p.proname, pg_get_function_identity_arguments(p.oid))), 'vazio')
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public', 'private') and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'policies_public', coalesce(md5(string_agg(tablename || '|' || policyname || '|' || permissive || '|' || cmd || '|' || roles::text || '|' || coalesce(qual, '') || '|' || coalesce(with_check, ''), E'\n' order by tablename, policyname)), 'vazio')
  from pg_policies where schemaname = 'public'
union all
select 'policies_storage', coalesce(md5(string_agg(tablename || '|' || policyname || '|' || permissive || '|' || cmd || '|' || roles::text || '|' || coalesce(qual, '') || '|' || coalesce(with_check, ''), E'\n' order by tablename, policyname)), 'vazio')
  from pg_policies where schemaname = 'storage' and policyname like 'project\_files\_%'
union all
select 'triggers', coalesce(md5(string_agg(c.relname || ':' || t.tgname || ':' || pg_get_triggerdef(t.oid), E'\n' order by c.relname, t.tgname)), 'vazio')
  from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and not t.tgisinternal
union all
select 'table_acl', coalesce(md5(string_agg(c.relname || '|' || c.relkind::text || '|' ||
    coalesce((select string_agg(coalesce(r.rolname, 'PUBLIC') || ':' || a.privilege_type, ',' order by coalesce(r.rolname, 'PUBLIC'), a.privilege_type)
              from aclexplode(coalesce(c.relacl, acldefault(case c.relkind when 'S' then 's' else 'r' end::"char", c.relowner))) a left join pg_roles r on r.oid = a.grantee), ''),
    E'\n' order by c.relname)), 'vazio')
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind in ('r', 'S')
union all
select 'schema_acl', coalesce(md5(string_agg(n.nspname || '|' || n.nspowner::regrole::text || '|' ||
    coalesce((select string_agg(coalesce(r.rolname, 'PUBLIC') || ':' || a.privilege_type || ':' || a.is_grantable::text, ',' order by coalesce(r.rolname, 'PUBLIC'), a.privilege_type)
              from aclexplode(coalesce(n.nspacl, acldefault('n', n.nspowner))) a left join pg_roles r on r.oid = a.grantee), ''),
    E'\n' order by n.nspname)), 'vazio')
  from pg_namespace n where n.nspname in ('public', 'private')
union all
select 'default_acl', coalesce(md5(string_agg(d.defaclrole::regrole::text || '|' || d.defaclobjtype::text || '|' ||
    coalesce((select string_agg(coalesce(r.rolname, 'PUBLIC') || ':' || a.privilege_type, ',' order by coalesce(r.rolname, 'PUBLIC'), a.privilege_type)
              from aclexplode(d.defaclacl) a left join pg_roles r on r.oid = a.grantee), ''),
    E'\n' order by d.defaclrole::regrole::text, d.defaclobjtype)), 'vazio')
  from pg_default_acl d where d.defaclnamespace = 'public'::regnamespace
union all
select 'columns', coalesce(md5(string_agg(table_name || '.' || column_name || '|' || data_type || '|' || is_nullable || '|' || coalesce(column_default, '') || '|' || is_identity || '|' || coalesce(identity_generation, ''), E'\n' order by table_name, column_name)), 'vazio')
  from information_schema.columns where table_schema = 'public'
union all
select 'constraints', coalesce(md5(string_agg(c.relname || '|' || k.conname || '|' || pg_get_constraintdef(k.oid), E'\n' order by c.relname, k.conname)), 'vazio')
  from pg_constraint k join pg_class c on c.oid = k.conrelid join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public'
union all
select 'indexes', coalesce(md5(string_agg(tablename || '|' || indexname || '|' || indexdef, E'\n' order by tablename, indexname)), 'vazio')
  from pg_indexes where schemaname = 'public'
union all
select 'enums', coalesce(md5(string_agg(t.typname || ':' || e.enumlabel, ',' order by t.typname, e.enumsortorder)), 'vazio')
  from pg_enum e join pg_type t on t.oid = e.enumtypid join pg_namespace n on n.oid = t.typnamespace where n.nspname = 'public'
union all
select 'rls_flags', coalesce(md5(string_agg(n.nspname || '.' || c.relname || ':' || c.relrowsecurity::text || ':' || c.relforcerowsecurity::text, ',' order by n.nspname, c.relname)), 'vazio')
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where c.relkind = 'r' and (n.nspname = 'public' or (n.nspname = 'storage' and c.relname = 'objects'))
SQL
}

storage_buckets() { q -c "select coalesce(json_agg(b order by b.id)::text, '[]') from (select id, name, public, file_size_limit, allowed_mime_types from storage.buckets) b"; }
storage_objs()    { q -c "select concat_ws(chr(31), bucket_id, name, coalesce(metadata->>'size', ''), coalesce(metadata->>'mimetype', ''), coalesce(metadata->>'cacheControl', '')) from storage.objects order by bucket_id, name"; }

compare_sections() { # $1 = antes, $2 = depois (linhas "chave|valor"); imprime OK/DIVERGE por chave
  local bad=0 k v after
  while IFS='|' read -r k v; do
    [ -n "$k" ] || continue
    after="$(printf '%s\n' "$2" | awk -F'|' -v key="$k" '$1 == key {print $2}')"
    if [ "$v" = "$after" ]; then echo "  OK       $k"; else echo "  DIVERGE  $k"; bad=1; fi
  done <<< "$1"
  return $bad
}

# =========================== 1) PREPARAÇÃO (dados reais) ======================
echo "== Preparação: dados no banco e arquivos REAIS no Storage =="
q <<'SQL'
insert into auth.users (id, email) values ('f0000000-0000-0000-0000-000000000001', 'backup@teste.local') on conflict do nothing;
insert into public.organizations (id, name) values ('f0000000-0000-0000-0000-0000000000aa', 'Org Backup'), ('f0000000-0000-0000-0000-0000000000ab', 'Org Backup 2') on conflict do nothing;
insert into public.profiles (id, organization_id, email, role) values ('f0000000-0000-0000-0000-000000000001', 'f0000000-0000-0000-0000-0000000000aa', 'backup@teste.local', 'owner') on conflict do nothing;
insert into public.clients (id, organization_id, name) values ('f0000000-0000-0000-0000-0000000000c1', 'f0000000-0000-0000-0000-0000000000aa', 'Cliente Backup') on conflict do nothing;
insert into public.properties (id, organization_id, client_id, name, property_type) values ('f0000000-0000-0000-0000-0000000000d1', 'f0000000-0000-0000-0000-0000000000aa', 'f0000000-0000-0000-0000-0000000000c1', 'Condomínio Backup', 'condominio') on conflict do nothing;
insert into public.projects (id, organization_id, property_id, name) values ('f0000000-0000-0000-0000-0000000000e1', 'f0000000-0000-0000-0000-0000000000aa', 'f0000000-0000-0000-0000-0000000000d1', 'Projeto Backup') on conflict do nothing;
insert into public.inspections (id, organization_id, project_id, summary) values ('f0000000-0000-0000-0000-0000000000f1', 'f0000000-0000-0000-0000-0000000000aa', 'f0000000-0000-0000-0000-0000000000e1', 'Vistoria de teste') on conflict do nothing;
update public.clients set notes = 'editado antes do backup' where id = 'f0000000-0000-0000-0000-0000000000c1';
SQL

SEED="$WORK/seed"; mkdir -p "$SEED"; : > "$WORK/manifesto_original.sha256"
# bucket|caminho|tipo|cache-control|bytes|opcional
OBJS=(
  "$BUCKET|${SEED_ORG1}/proj/foto.jpg|image/jpeg|max-age=3600|262144|"
  "$BUCKET|${SEED_ORG1}/proj/subpasta/planta final (rev 2).pdf|application/pdf||102400|"
  "$BUCKET|${SEED_ORG1}/proj/relatorio vistoria.txt|text/plain||2048|"
  "$BUCKET|${SEED_ORG2}/doc/contrato.bin|application/octet-stream||51200|"
  "$BUCKET|${SEED_ORG1}/proj/relatório-vistoria ç.txt|text/plain||1024|opcional"
)
n=0
for spec in "${OBJS[@]}"; do
  IFS='|' read -r b name mime cache bytes opt <<< "$spec"
  mkdir -p "$SEED/$b/$(dirname "$name")"
  head -c "$bytes" /dev/urandom > "$SEED/$b/$name"
  if api_put "$b" "$name" "$mime" "$SEED/$b/$name" "$cache"; then
    (cd "$SEED" && sha256sum "$b/$name") >> "$WORK/manifesto_original.sha256"
    n=$((n + 1)); org="${name%%/*}"
    if [ "$org" = "$SEED_ORG1" ]; then proj="'f0000000-0000-0000-0000-0000000000e1'"; else proj="null"; fi
    q -c "insert into public.files (id, organization_id, project_id, storage_path, original_name, mime_type, size_bytes, kind)
          values ('f0000000-0000-0000-0000-00000000b$(printf '%03d' "$n")', '$org', $proj, '$name', '$(basename "$name")', '$mime', $bytes, 'documento') on conflict do nothing" >/dev/null
  elif [ "$opt" = "opcional" ]; then
    echo "INFO: o Storage local recusou o nome '$name'; esse caso não é coberto neste teste."
    rm -f "$SEED/$b/$name"
  else
    echo "ERRO: falha ao enviar '$name' ao Storage." >&2; exit 1
  fi
done
echo "$n objeto(s) enviados ao Storage local."
[ "$n" -ge 4 ] || { echo "ERRO: menos objetos do que o esperado foram enviados."; exit 1; }

BEFORE_DATA="$(data_fp)"; BEFORE_STRUCT="$(struct_fp | tr -d ' ')"
BEFORE_BUCKETS="$(storage_buckets)"; BEFORE_OBJS="$(storage_objs)"
[ "$(printf '%s\n' "$BEFORE_OBJS" | grep -c .)" = "$n" ] || { echo "ERRO: storage.objects não lista os $n objetos enviados."; exit 1; }
[ "$(q -c 'select count(*) from public.audit_log')" -gt 0 ] || { echo "ERRO: audit_log vazio antes do backup."; exit 1; }
[ "$(q -c "select count(*) from pg_policies where schemaname='storage' and policyname like 'project\\_files\\_%'")" = "3" ] \
  || { echo "ERRO: esperava 3 políticas project_files_* no Storage antes do backup."; exit 1; }

# ================================ 2) BACKUP ===================================
echo "== BACKUP =="
# --- [1] Banco: public + private; fora do contêiner (perda completa = nada do backup fica no banco) ---
docker exec "$C" pg_dump -U postgres -d postgres -Fc --schema=public --schema=private > "$WORK/lv_backup.dump"
SIZE="$(wc -c < "$WORK/lv_backup.dump" | tr -d ' ')"
[ "$SIZE" -gt 1000 ] || { echo "ERRO: dump do banco vazio."; exit 1; }
echo "[1] dump (public + private): ${SIZE} bytes"

# Completude do dump: o índice do arquivo precisa conter TUDO que existe no catálogo vivo.
docker exec -i "$C" pg_restore -l < "$WORK/lv_backup.dump" > "$WORK/toc.txt"
live_funcs="$(q -c "select n.nspname || '.' || p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public','private') and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e') order by 1" | sort -u)"
live_tables="$(q -c "select schemaname || '.' || tablename from pg_tables where schemaname = 'public' order by 1" | sort -u)"
live_policies="$(q -c "select count(*) from pg_policies where schemaname = 'public'")"
live_triggers="$(q -c "select count(*) from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and not t.tgisinternal")"
COMPLETO=1
[ "$(toc_set FUNCTION < "$WORK/toc.txt" | grep -E '^(public|private)\.')" = "$live_funcs" ] || { echo "ERRO: funções do dump != funções do banco (public/private)."; diff <(toc_set FUNCTION < "$WORK/toc.txt" | grep -E '^(public|private)\.') <(echo "$live_funcs") || true; COMPLETO=0; }
[ "$(toc_set TABLE < "$WORK/toc.txt" | grep -E '^public\.')" = "$live_tables" ] || { echo "ERRO: tabelas do dump != tabelas do banco."; COMPLETO=0; }
[ "$(toc_count POLICY < "$WORK/toc.txt")" = "$live_policies" ] || { echo "ERRO: nº de políticas no dump != banco ($live_policies)."; COMPLETO=0; }
[ "$(toc_count TRIGGER < "$WORK/toc.txt")" = "$live_triggers" ] || { echo "ERRO: nº de gatilhos no dump != banco ($live_triggers)."; COMPLETO=0; }
grep -qE ' SCHEMA - private ' "$WORK/toc.txt" || { echo "ERRO: o dump não contém o schema private."; COMPLETO=0; }
grep -qE ' TYPE public app_role ' "$WORK/toc.txt" || { echo "ERRO: o dump não contém o tipo public.app_role."; COMPLETO=0; }
[ "$COMPLETO" = "1" ] || { echo "ERRO: backup do banco INCOMPLETO (índice do dump: $WORK/toc.txt)."; exit 1; }
echo "[1] completude do dump conferida (funções, tabelas, políticas, gatilhos, schema private, tipo)"

# --- [1] Itens que NÃO estão no dump: políticas do Storage, privilégios padrão, dono/ACL dos schemas ---
q -c "select format('create policy %I on storage.objects as %s for %s to %s%s%s;', policyname, lower(permissive), lower(cmd), array_to_string(roles, ', '),
        coalesce(E'\n  using (' || qual || ')', ''), coalesce(E'\n  with check (' || with_check || ')', ''))
      from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'project\\_files\\_%' order by policyname" > "$WORK/storage_policies.sql"
[ "$(grep -c '^create policy' "$WORK/storage_policies.sql")" = "3" ] || { echo "ERRO: backup das políticas do Storage incompleto."; exit 1; }
q <<'SQL' > "$WORK/default_acl.sql"
select format('alter default privileges for role %s in schema public grant %s on %s to %s;', d.defaclrole::regrole, a.privilege_type,
       case d.defaclobjtype when 'r' then 'tables' when 'S' then 'sequences' when 'f' then 'functions' when 'T' then 'types' else 'tables' end,
       case when a.grantee = 0 then 'public' else a.grantee::regrole::text end)
from pg_default_acl d cross join lateral aclexplode(d.defaclacl) a
where d.defaclnamespace = 'public'::regnamespace order by 1;
SQL
q <<'SQL' > "$WORK/schema_acl.sql"
select stmt from (
  select 1 as k, format('alter schema %I owner to %s;', n.nspname, n.nspowner::regrole) as stmt
    from pg_namespace n where n.nspname in ('public', 'private')
  union all
  select 2, format('grant %s on schema %I to %s;', a.privilege_type, n.nspname, case when a.grantee = 0 then 'public' else a.grantee::regrole::text end)
    from pg_namespace n cross join lateral aclexplode(coalesce(n.nspacl, acldefault('n', n.nspowner))) a
    where n.nspname in ('public', 'private') and a.grantee <> n.nspowner
) s order by k, stmt;
SQL
echo "[1] políticas do Storage ($(grep -c '^create policy' "$WORK/storage_policies.sql")), privilégios padrão ($(grep -c . "$WORK/default_acl.sql")) e ACL de schemas ($(grep -c . "$WORK/schema_acl.sql")) exportados"

# --- [2] Metadados: configuração dos buckets + registros de TODOS os objetos ---
storage_buckets > "$WORK/buckets.json"
storage_objs > "$WORK/objetos.us"
grep -q "\"id\":\"$BUCKET\"" "$WORK/buckets.json" || grep -q "\"id\" *: *\"$BUCKET\"" "$WORK/buckets.json" || { echo "ERRO: bucket $BUCKET ausente no backup de buckets."; exit 1; }
[ "$(grep -c . "$WORK/objetos.us")" = "$n" ] || { echo "ERRO: backup de metadados não cobre todos os objetos."; exit 1; }
echo "[2] metadados: $(bucket_bodies "$WORK/buckets.json" | grep -c .) bucket(s), $(grep -c . "$WORK/objetos.us") objeto(s)"

# --- [3] Conteúdo: download de TODOS os objetos + manifesto SHA-256 ---
mkdir -p "$WORK/conteudo"; : > "$WORK/manifesto_backup.sha256"
while IFS="$US" read -r -u 3 b name _size _mime _cache; do
  [ -n "$name" ] || continue
  mkdir -p "$WORK/conteudo/$b/$(dirname "$name")"
  api_get "$b" "$name" "$WORK/conteudo/$b/$name"
  (cd "$WORK/conteudo" && sha256sum "$b/$name") >> "$WORK/manifesto_backup.sha256"
done 3< "$WORK/objetos.us"
(cd "$WORK/conteudo" && sha256sum -c "$WORK/manifesto_backup.sha256" >/dev/null) || { echo "ERRO: conteúdo exportado não confere com o manifesto."; exit 1; }
cmp -s <(sort "$WORK/manifesto_original.sha256") <(sort "$WORK/manifesto_backup.sha256") || { echo "ERRO: o conteúdo exportado difere do original enviado."; exit 1; }
echo "[3] conteúdo exportado e conferido: $(grep -c . "$WORK/manifesto_backup.sha256") arquivo(s) (original == backup)"

# ======================= 3) DESASTRE: PERDA COMPLETA (destrutivo) ============
echo "== DESASTRE SIMULADO: public, private, políticas do Storage, buckets e arquivos =="
assert_local_disposable
for pol in project_files_select project_files_insert project_files_update; do
  q -c "drop policy if exists $pol on storage.objects"
done
q -c "drop schema public cascade; drop schema private cascade; create schema public;"
while IFS="$US" read -r -u 3 b name _size _mime _cache; do
  [ -n "$name" ] && api_del "$b" "$name"
done 3< "$WORK/objetos.us"
api_bucket_del "$BUCKET"

LOST=1
[ "$(q -c "select count(*) from pg_tables where schemaname = 'public'")" = "0" ] || { echo "ERRO: ainda há tabelas em public."; LOST=0; }
[ "$(q -c "select (to_regnamespace('private') is null)::text")" = "true" ] || { echo "ERRO: o schema private ainda existe."; LOST=0; }
[ "$(q -c "select count(*) from pg_policies where schemaname = 'storage' and policyname like 'project\\_files\\_%'")" = "0" ] || { echo "ERRO: ainda há políticas do Storage."; LOST=0; }
[ "$(q -c "select count(*) from storage.buckets where id = '$BUCKET'")" = "0" ] || { echo "ERRO: o bucket ainda existe."; LOST=0; }
[ "$(q -c "select count(*) from storage.objects")" = "0" ] || { echo "ERRO: ainda há registros de objetos."; LOST=0; }
FIRST_NAME="$(head -n1 "$WORK/objetos.us" | cut -d"$US" -f2)"
[ "$(api_code "$BUCKET" "$FIRST_NAME")" != "200" ] || { echo "ERRO: um arquivo continua acessível após o desastre."; LOST=0; }
[ "$LOST" = "1" ] || { echo "ERRO: o desastre simulado não removeu tudo; o teste seria enganoso."; exit 1; }
echo "perda confirmada: public e private ausentes; políticas, bucket, registros e arquivos do Storage ausentes"

# =============================== 4) RESTAURAÇÃO ===============================
echo "== RESTAURAÇÃO (ordem de dependência) =="
qa < "$WORK/default_acl.sql"                                   # privilégios padrão da plataforma
docker exec -i "$C" pg_restore -f - < "$WORK/lv_backup.dump" | grep -ni -B 3 -A 3 "ALTER DEFAULT PRIVILEGES" > "$WORK/default_acl_dump.txt" || true
echo "== ACLs DE DEFAULT ENCONTRADAS NO DUMP =="
cat "$WORK/default_acl_dump.txt"
# Remove somente DEFAULT ACL de public, já restaurados separadamente acima.
grep -vE '^[0-9]+;[[:space:]]+[0-9]+[[:space:]]+[0-9]+[[:space:]]+DEFAULT ACL public DEFAULT PRIVILEGES ' "$WORK/toc.txt" > "$WORK/restore.toc"
docker exec -i "$C" sh -c 'cat > /tmp/lv-restore.toc' < "$WORK/restore.toc"
set +e
docker exec -i "$C" pg_restore -U postgres -d postgres -L /tmp/lv-restore.toc < "$WORK/lv_backup.dump" 2> "$WORK/restore.log"
set -e
# Único erro tolerado: o dump trazer CREATE SCHEMA public e o schema já ter sido recriado.
BAD_ERRORS="$(grep -E '^pg_restore: error' "$WORK/restore.log" | grep -v 'schema "public" already exists' || true)"
[ -z "$BAD_ERRORS" ] || { echo "ERRO: pg_restore reportou erros:"; echo "$BAD_ERRORS"; exit 1; }
qa < "$WORK/schema_acl.sql"                                    # dono e privilégios dos schemas
q < "$WORK/storage_policies.sql"                               # políticas de storage.objects (dependem de private)
while read -r body; do                                         # buckets: configuração exportada
  [ -n "$body" ] && api_bucket_create "$body"
done < <(bucket_bodies "$WORK/buckets.json")
while IFS="$US" read -r -u 3 b name _size mime cache; do       # arquivos: conteúdo + tipo + cacheControl
  [ -n "$name" ] || continue
  api_put "$b" "$name" "$mime" "$WORK/conteudo/$b/$name" "$cache"
done 3< "$WORK/objetos.us"

# ============================= 5) VERIFICAÇÃO =================================
echo "== VERIFICAÇÃO (antes x depois) =="
RESULT_DB="FALHOU"; RESULT_META="FALHOU"; RESULT_CONTENT="FALHOU"

echo "[1] BANCO — estrutura:"
AFTER_STRUCT="$(struct_fp | tr -d ' ')"
DB_OK=1
compare_sections "$BEFORE_STRUCT" "$AFTER_STRUCT" || DB_OK=0
echo "[1] BANCO — dados:"
AFTER_DATA="$(data_fp 2>&1 || true)"
compare_sections "$BEFORE_DATA" "$AFTER_DATA" || DB_OK=0
# Comportamento após restaurar: funções chamáveis, proteção contra exclusão e imutabilidade da auditoria.
q -c "select private.user_org_id()" >/dev/null || DB_OK=0
q -c "select public.dashboard_summary()" >/dev/null || DB_OK=0
if q -c "delete from public.clients where id = 'f0000000-0000-0000-0000-0000000000c1'" >/dev/null 2>&1; then echo "  FALHA: exclusão física voltou a funcionar"; DB_OK=0; fi
if q -c "update public.audit_log set action = action where id = (select min(id) from public.audit_log)" >/dev/null 2>&1; then echo "  FALHA: audit_log voltou a ser alterável"; DB_OK=0; fi
[ "$DB_OK" = "1" ] && RESULT_DB="OK"

echo "[2] METADADOS:"
META_OK=1
AFTER_BUCKETS="$(storage_buckets)"; AFTER_OBJS="$(storage_objs)"
if [ "$BEFORE_BUCKETS" = "$AFTER_BUCKETS" ]; then echo "  OK       configuração dos buckets"; else echo "  DIVERGE  configuração dos buckets"; echo "    antes:  $BEFORE_BUCKETS"; echo "    depois: $AFTER_BUCKETS"; META_OK=0; fi
if [ "$BEFORE_OBJS" = "$AFTER_OBJS" ]; then echo "  OK       registros dos objetos (bucket, caminho, tamanho, tipo, cacheControl)"; else echo "  DIVERGE  registros dos objetos"; diff <(echo "$BEFORE_OBJS") <(echo "$AFTER_OBJS") || true; META_OK=0; fi
ORPHANS="$(q -c "select (select count(*) from public.files f where not exists (select 1 from storage.objects o where o.bucket_id = '$BUCKET' and o.name = f.storage_path))
                      + (select count(*) from storage.objects o where o.bucket_id = '$BUCKET' and not exists (select 1 from public.files f where f.storage_path = o.name))")"
if [ "$ORPHANS" = "0" ]; then echo "  OK       coerência public.files <-> storage.objects (todos os registros)"; else echo "  DIVERGE  $ORPHANS registro(s) órfão(s)"; META_OK=0; fi
[ "$(q -c "select not public from storage.buckets where id = '$BUCKET'")" = "t" ] || { echo "  DIVERGE  o bucket deixou de ser privado"; META_OK=0; }
[ "$META_OK" = "1" ] && RESULT_META="OK"

echo "[3] CONTEÚDO:"
mkdir -p "$WORK/restaurado"
while IFS="$US" read -r -u 3 b name _size _mime _cache; do
  [ -n "$name" ] || continue
  mkdir -p "$WORK/restaurado/$b/$(dirname "$name")"
  api_get "$b" "$name" "$WORK/restaurado/$b/$name"
done 3< "$WORK/objetos.us"
if (cd "$WORK/restaurado" && sha256sum -c "$WORK/manifesto_original.sha256" >/dev/null) \
   && [ "$(find "$WORK/restaurado" -type f | wc -l | tr -d ' ')" = "$(grep -c . "$WORK/manifesto_original.sha256")" ]; then
  echo "  OK       SHA-256 de $(grep -c . "$WORK/manifesto_original.sha256") arquivo(s): original == restaurado"
  RESULT_CONTENT="OK"
else
  echo "  DIVERGE  conteúdo restaurado difere do original"
fi

echo ""
echo "[1] BANCO     (public + private + políticas do Storage): $RESULT_DB"
echo "[2] METADADOS (buckets + registros de todos os objetos + coerência): $RESULT_META"
echo "[3] CONTEÚDO  (SHA-256 de todos os arquivos): $RESULT_CONTENT"

trap - ERR
if [ "$RESULT_DB" = "OK" ] && [ "$RESULT_META" = "OK" ] && [ "$RESULT_CONTENT" = "OK" ]; then
  rm -rf "$WORK"
  echo "OK: perda completa simulada (public, private, políticas, buckets, arquivos) e restaurada; os TRÊS componentes conferem, no ambiente LOCAL."
  echo "    (Valida o PROCEDIMENTO. Não valida backups gerenciados de produção. Fora de escopo: schema auth/2FA — ver docs/BACKUP.md.)"
else
  echo "FALHOU: ao menos um componente não foi restaurado corretamente (arquivos de apoio: $WORK)." >&2
  exit 1
fi
