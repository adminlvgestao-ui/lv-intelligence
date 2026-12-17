// Executa de verdade as RECUSAS dos scripts perigosos (não dependem de Docker nem de Supabase).
import test from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";

const FRASE = "SIM-APAGAR-BANCO-LOCAL-DESCARTAVEL";
const cleanEnv = { PATH: process.env.PATH, HOME: process.env.HOME, ...(process.env.TMPDIR ? { TMPDIR: process.env.TMPDIR } : {}) };
const run = (cmd, args, env = {}) => spawnSync(cmd, args, { env: { ...cleanEnv, ...env }, encoding: "utf8" });

test("backup destrutivo: recusa sem autorização explícita", () => {
  const r = run("bash", ["scripts/test-backup-restore.sh"]);
  assert.equal(r.status, 2);
  assert.match(r.stderr, /LV_CONFIRMA_DESTRUICAO_LOCAL/);
});

test("backup destrutivo: recusa com frase de autorização incorreta", () => {
  const r = run("bash", ["scripts/test-backup-restore.sh"], { LV_CONFIRMA_DESTRUICAO_LOCAL: "sim" });
  assert.equal(r.status, 2);
});

for (const v of ["DATABASE_URL", "SUPABASE_DB_URL", "POSTGRES_URL", "PGHOST"]) {
  test(`backup destrutivo: recusa quando ${v} aponta para conexão externa`, () => {
    const r = run("bash", ["scripts/test-backup-restore.sh"], { LV_CONFIRMA_DESTRUICAO_LOCAL: FRASE, [v]: "externo" });
    assert.equal(r.status, 2);
    assert.match(r.stderr, new RegExp(v));
  });
}

test("backup destrutivo: mesmo autorizado, recusa se não houver o contêiner local do Supabase", () => {
  const r = run("bash", ["scripts/test-backup-restore.sh"], { LV_CONFIRMA_DESTRUICAO_LOCAL: FRASE });
  assert.equal(r.status, 2);
  assert.match(r.stderr, /docker|contêiner|supabase/i);
});

test("teste de MFA real: recusa URL que não seja local", () => {
  const r = run("node", ["scripts/test-mfa-real.mjs"], {
    SUPABASE_URL: "https://abc.supabase.co", SUPABASE_ANON_KEY: "x", SUPABASE_SERVICE_ROLE_KEY: "y",
  });
  assert.equal(r.status, 2);
  assert.match(r.stderr, /LOCAL/);
});

test("teste de MFA real: recusa sem variáveis", () => {
  assert.equal(run("node", ["scripts/test-mfa-real.mjs"]).status, 2);
});

test("provisionamento: recusa sem variáveis obrigatórias", () => {
  assert.equal(run("node", ["scripts/provision-admin.mjs"]).status, 1);
});
