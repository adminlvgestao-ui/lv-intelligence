// Verificações do script de backup/restauração SEM executá-lo contra um banco:
//  (a) o que o script faz está desenhado para a perda COMPLETA (public, private, políticas, buckets, arquivos);
//  (b) as funções puras do script são EXECUTADAS aqui (parser do índice do pg_restore, URL, JSON de buckets);
//  (c) as travas de segurança continuam presentes.
// A execução real (pg_dump/pg_restore/Storage) só acontece no GitHub Actions — ver docs/TESTES.md.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, writeFileSync, mkdtempSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { tmpdir } from "node:os";
import path from "node:path";

const script = readFileSync("scripts/test-backup-restore.sh", "utf8");
const at = (needle, from = 0) => {
  const i = script.indexOf(needle, from);
  assert.ok(i >= 0, `não encontrado no script: ${needle}`);
  return i;
};

test("backup do banco leva os schemas public E private", () => {
  assert.match(script, /pg_dump[^\n]*--schema=public[^\n]*--schema=private/);
});

test("dump é gravado FORA do banco e restaurado a partir desse arquivo", () => {
  assert.match(script, /pg_dump[^\n]*> "\$WORK\/lv_backup\.dump"/);
  assert.match(script, /pg_restore[^\n]*< "\$WORK\/lv_backup\.dump"/);
});

test("completude do dump é conferida contra o catálogo vivo antes do desastre", () => {
  const completude = at("Completude do dump");
  const desastre = at("DESASTRE SIMULADO: public");
  assert.ok(completude < desastre);
  for (const kw of ["toc_set FUNCTION", "toc_set TABLE", "toc_count POLICY", "toc_count TRIGGER", "SCHEMA - private", "TYPE public app_role"]) {
    assert.ok(script.includes(kw), `completude não confere: ${kw}`);
  }
});

test("o desastre apaga public, private, políticas do Storage, objetos e buckets", () => {
  const d = at("DESASTRE SIMULADO: public");
  for (const kw of ["drop policy if exists", "drop schema public cascade", "drop schema private cascade", "api_del ", "api_bucket_del "]) {
    assert.ok(script.indexOf(kw, d) > d, `o desastre não executa: ${kw}`);
  }
});

test("o desastre é CONFIRMADO antes de restaurar (perda real, sem estruturas intactas)", () => {
  const confirma = at("perda confirmada");
  for (const kw of ["to_regnamespace('private') is null", "storage.buckets where id", "from storage.objects", "policyname like"]) {
    assert.ok(script.slice(at("DESASTRE SIMULADO: public"), confirma).includes(kw), `perda não verificada: ${kw}`);
  }
  assert.ok(at("o desastre simulado não removeu tudo") < confirma);
});

test("restauração segue a ordem de dependência", () => {
  const r = at("RESTAURAÇÃO (ordem");
  const ordem = [
    "qa < \"$WORK/default_acl.sql\"",
    "pg_restore -U postgres",
    "qa < \"$WORK/schema_acl.sql\"",
    "q < \"$WORK/storage_policies.sql\"",
    "api_bucket_create",
    "api_put \"$b\" \"$name\" \"$mime\"",
  ].map((k) => at(k, r));
  assert.deepEqual([...ordem].sort((a, b) => a - b), ordem);
  assert.ok(script.includes("DEFAULT ACL public DEFAULT PRIVILEGES"));
  assert.ok(script.includes("cat > /tmp/lv-restore.toc"));
  assert.ok(script.includes("-L /tmp/lv-restore.toc"));
});

test("buckets.json é escrito E lido na restauração (não é arquivo morto)", () => {
  assert.ok(script.includes('storage_buckets > "$WORK/buckets.json"'));
  assert.ok(script.includes('bucket_bodies "$WORK/buckets.json"'));
  assert.ok(script.indexOf("api_bucket_create", at("RESTAURAÇÃO (ordem")) > 0);
});

test("escopo do Storage cobre TODOS os objetos (sem filtro por prefixo de organização)", () => {
  const f = script.slice(at("storage_objs()"), at("compare_sections()"));
  assert.doesNotMatch(f.split("\n")[0], /name like/);
  assert.doesNotMatch(script.slice(at("2) BACKUP") > 0 ? at("== BACKUP ==") : 0, at("DESASTRE SIMULADO: public")), /name like '\$\{SEED_ORG/);
});

test("comparação antes x depois cobre todas as seções exigidas", () => {
  for (const s of ["functions", "function_acl", "policies_public", "policies_storage", "triggers", "table_acl", "schema_acl", "default_acl", "columns", "constraints", "indexes", "enums", "rls_flags"]) {
    assert.match(script, new RegExp(`'${s}'`), `seção ausente: ${s}`);
  }
  assert.match(script, /storage_buckets/);
  assert.match(script, /sha256sum -c "\$WORK\/manifesto_original\.sha256"/);
});

test("sucesso só é declarado quando os TRÊS componentes passam", () => {
  assert.match(script, /\[ "\$RESULT_DB" = "OK" \] && \[ "\$RESULT_META" = "OK" \] && \[ "\$RESULT_CONTENT" = "OK" \]/);
});

test("travas preservadas e a verificação de descartabilidade roda ANTES de qualquer destruição", () => {
  for (const kw of ["LV_CONFIRMA_DESTRUICAO_LOCAL", "SIM-APAGAR-BANCO-LOCAL-DESCARTAVEL", "DATABASE_URL", "PGHOST", "supabase/postgres", "APAGAR-LOCAL", "127.0.0.1", "not like 'f0000000-%'"]) {
    assert.ok(script.includes(kw), `trava ausente: ${kw}`);
  }
  const firstDestroy = at("drop policy if exists");
  const calls = [...script.matchAll(/^assert_local_disposable$/gm)].map((m) => m.index);
  assert.ok(calls.length >= 2, "assert_local_disposable deve rodar no início e antes de destruir");
  assert.ok(calls[0] < at("Preparação") && calls[calls.length - 1] < firstDestroy);
});

test("a trava da frase de autorização é a PRIMEIRA ação executável do script e aborta se ausente", () => {
  const guard = at('[ "${LV_CONFIRMA_DESTRUICAO_LOCAL:-}" = "$FRASE" ]');
  assert.ok(script.slice(guard, guard + 400).includes("|| die"));
  const antes = script.slice(0, guard).split("\n").filter((l) => /^\s*(docker|curl|q |qa |eval |supabase)/.test(l));
  assert.deepEqual(antes, [], "nenhum comando pode rodar antes da trava");
});

test("a verificação de descartabilidade cobre também o Storage (escopo ampliado)", () => {
  const fn = script.slice(at("assert_local_disposable() {"), at("assert_local_disposable\n"));
  assert.match(fn, /storage\.objects/);
  assert.match(fn, /storage\.buckets/);
});

// ---- Funções puras executadas de verdade ----
const pure = script.slice(at("# >>> funções puras"), at("# <<< funções puras"));
const dir = mkdtempSync(path.join(tmpdir(), "lvpure-"));
const sh = (body, input) => {
  writeFileSync(path.join(dir, "puras.sh"), pure);
  return spawnSync("bash", ["-c", `source ${dir}/puras.sh\n${body}`], { input, encoding: "utf8" });
};

const TOC = `;
; Archive created at 2026-12-10
7; 2615 16399 SCHEMA - private postgres
1021; 1247 16410 TYPE public app_role postgres
390; 1255 16420 FUNCTION private user_org_id() postgres
391; 1255 16421 FUNCTION private apply_standard_triggers(text, text[]) postgres
392; 1255 16422 FUNCTION public dashboard_summary() postgres
220; 1259 16500 TABLE public clients postgres
4100; 0 16500 TABLE DATA public clients postgres
5200; 3256 16600 POLICY public clients clients_select postgres
5300; 2620 16700 TRIGGER public clients clients_audit postgres
6000; 0 0 ACL private FUNCTION user_org_id() postgres
`;

test("parser do índice do pg_restore: funções (inclui schema private, ignora ACL)", () => {
  const r = sh("toc_set FUNCTION", TOC);
  assert.equal(r.stdout.trim(), "private.apply_standard_triggers\nprivate.user_org_id\npublic.dashboard_summary");
});

test("parser do índice do pg_restore: tabelas não contam 'TABLE DATA'", () => {
  assert.equal(sh("toc_set TABLE", TOC).stdout.trim(), "public.clients");
});

test("parser do índice do pg_restore: contagem de políticas e gatilhos", () => {
  assert.equal(sh("toc_count POLICY", TOC).stdout.trim(), "1");
  assert.equal(sh("toc_count TRIGGER", TOC).stdout.trim(), "1");
});

test("um dump SEM o schema private seria reprovado pela checagem de completude", () => {
  const semPrivate = TOC.split("\n").filter((l) => !/ private /.test(l)).join("\n");
  const funcs = sh("toc_set FUNCTION | grep -E '^(public|private)\\.'", semPrivate).stdout.trim();
  const esperado = "private.apply_standard_triggers\nprivate.user_org_id\npublic.dashboard_summary";
  assert.notEqual(funcs, esperado);
  assert.doesNotMatch(semPrivate, / SCHEMA - private /);
});

test("urlenc codifica espaços, parênteses e acentos preservando as barras", () => {
  assert.equal(sh('urlenc "a/b c (1)/relatório ç.txt"').stdout, "a/b%20c%20%281%29/relat%C3%B3rio%20%C3%A7.txt");
});

test("bucket_bodies gera um corpo por bucket e omite campos nulos", () => {
  const f = path.join(dir, "b.json");
  writeFileSync(f, JSON.stringify([
    { id: "project-files", name: "project-files", public: false, file_size_limit: null, allowed_mime_types: null },
    { id: "outro", name: "outro", public: true, file_size_limit: 1000, allowed_mime_types: ["image/png"] },
  ]));
  const linhas = sh(`bucket_bodies ${f}`).stdout.trim().split("\n").map((l) => JSON.parse(l));
  assert.deepEqual(linhas[0], { id: "project-files", name: "project-files", public: false });
  assert.deepEqual(linhas[1], { id: "outro", name: "outro", public: true, file_size_limit: 1000, allowed_mime_types: ["image/png"] });
});
