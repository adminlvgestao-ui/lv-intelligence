// Verificações ESTÁTICAS dos arquivos SQL (não substituem a execução no PostgreSQL; ver docs/TESTES.md).
import test from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import path from "node:path";

const root = process.cwd();
const migDir = path.join(root, "supabase", "migrations");
const testDir = path.join(root, "supabase", "tests", "database");
const migFiles = readdirSync(migDir).filter((f) => f.endsWith(".sql")).sort();
const sql = migFiles.map((f) => readFileSync(path.join(migDir, f), "utf8")).join("\n");

test("planos pgTAP: plan(N) é igual ao número de asserções em cada arquivo", () => {
  const files = readdirSync(testDir).filter((f) => f.endsWith(".test.sql"));
  assert.ok(files.length >= 3);
  for (const f of files) {
    const s = readFileSync(path.join(testDir, f), "utf8");
    const plan = Number(s.match(/select plan\((\d+)\)/)[1]);
    const asserts = (s.match(/^select (?:is|ok|lives_ok|throws_ok)\(/gm) || []).length;
    const numbered = (s.match(/'(\d+)\. /g) || []).length;
    assert.equal(plan, asserts, `${f}: plan(${plan}) != ${asserts} asserções`);
    assert.equal(numbered, asserts, `${f}: há asserções sem número na descrição (${numbered}/${asserts})`);
  }
});

test("nenhuma migração contém comandos destrutivos de dados", () => {
  const forbidden = /^\s*(drop\s+(table|column|schema)\b|truncate\s|delete\s+from\b)/im;
  assert.deepEqual(migFiles.filter((f) => forbidden.test(readFileSync(path.join(migDir, f), "utf8"))), []);
});

test("toda tabela criada em public tem RLS ativado", () => {
  const created = [...sql.matchAll(/create table public\.(\w+)/gi)].map((m) => m[1]);
  const direct = [...sql.matchAll(/alter table public\.(\w+) enable row level security/gi)].map((m) => m[1]);
  const viaHelper = [...sql.matchAll(/foreach t in array array\[([^\]]+)\]/gi)].flatMap((m) => [...m[1].matchAll(/'(\w+)'/g)].map((x) => x[1]));
  const protectedTables = new Set([...direct, ...viaHelper]);
  assert.deepEqual(created.filter((t) => !protectedTables.has(t)), []);
});

test("auditoria (LGPD): toda tabela tem lista explícita de colunas auditáveis, sem dados pessoais", () => {
  const created = [...sql.matchAll(/create table public\.(\w+)/gi)].map((m) => m[1]).filter((t) => t !== "audit_log");
  const audited = new Map(
    [...sql.matchAll(/apply_standard_triggers\(\s*'(\w+)'\s*,\s*array\[([^\]]*)\]\s*\)/g)]
      .map(([, table, cols]) => [table, cols]),
  );
  for (const [, table, cols] of sql.matchAll(/create trigger \w+\s+after insert or update or delete on public\.(\w+)\s+for each row execute function private\.audit_row\(([^)]*)\)/gi)) {
    audited.set(table, cols);
  }
  assert.deepEqual([...audited.keys()].sort(), [...created].sort(), "toda tabela auditada precisa declarar suas colunas");
  const personal = ["name", "email", "full_name", "document", "phone", "contact_name", "notes", "summary", "street", "number", "district", "city", "state", "zip_code", "storage_path", "original_name", "mime_type"];
  for (const [table, cols] of audited) {
    const list = [...cols.matchAll(/'(\w+)'/g)].map((m) => m[1]);
    const leak = list.filter((c) => personal.includes(c));
    assert.deepEqual(leak, [], `${table}: colunas pessoais na auditoria: ${leak}`);
  }
});

test("audit_row grava somente colunas autorizadas (nunca a linha completa)", () => {
  const fn = sql.slice(sql.indexOf("create function private.audit_row()"), sql.indexOf("-- Funções de aplicação padronizada"));
  assert.match(fn, /tg_argv/);
  const insert = fn.slice(fn.indexOf("insert into public.audit_log"));
  assert.doesNotMatch(insert, /_full/, "o INSERT do audit_log não pode usar a linha completa");
});

test("audit_log é imutável: gatilhos de UPDATE/DELETE e TRUNCATE presentes", () => {
  assert.match(sql, /audit_log_no_update_delete/);
  assert.match(sql, /audit_log_no_truncate/);
});
