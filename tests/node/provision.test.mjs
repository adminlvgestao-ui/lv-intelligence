// Testa a ORDEM do provisionamento com um "Supabase falso" em memória:
// recusas acontecem ANTES de qualquer convite; falha tardia desfaz só a conta criada na execução.
import test from "node:test";
import assert from "node:assert/strict";
import { provision, ProvisionError } from "../../scripts/lib/provision.mjs";

function fake({ orgs = [], profiles = [], users = [], failProfileInsert = false } = {}) {
  const calls = { invite: 0, deleteUser: [], orgInsert: 0, profileInsert: 0 };
  const tables = { organizations: orgs, profiles };
  const admin = {
    from(table) {
      const st = { op: "select", filters: [], payload: null, single: false, limit: null };
      const q = {
        select() { return q; },
        insert(p) { st.op = "insert"; st.payload = p; return q; },
        is(c) { st.filters.push((r) => r[c] == null); return q; },
        eq(c, v) { st.filters.push((r) => r[c] === v); return q; },
        limit(n) { st.limit = n; return q; },
        single() { st.single = true; return q; },
        then(res, rej) { return Promise.resolve(run()).then(res, rej); },
      };
      function run() {
        if (st.op === "insert") {
          if (table === "profiles") { calls.profileInsert++; if (failProfileInsert) return { data: null, error: { message: "falha simulada" } }; }
          if (table === "organizations") calls.orgInsert++;
          const row = { id: table === "organizations" ? "org-novo" : st.payload.id, deleted_at: null, ...st.payload };
          tables[table].push(row);
          return { data: st.single ? row : [row], error: null };
        }
        let rows = tables[table].filter((r) => st.filters.every((f) => f(r)));
        if (st.limit) rows = rows.slice(0, st.limit);
        return { data: st.single ? rows[0] ?? null : rows, error: st.single && !rows[0] ? { message: "não encontrado" } : null };
      }
      return q;
    },
    auth: { admin: {
      listUsers: async () => ({ data: { users }, error: null }),
      inviteUserByEmail: async (email) => { calls.invite++; const u = { id: `u-${email}`, email }; users.push(u); return { data: { user: u }, error: null }; },
      deleteUser: async (id) => { calls.deleteUser.push(id); return { error: null }; },
    } },
  };
  return { admin, calls };
}
const EMAIL = "adminlvgestao@gmail.com";

test("já existe OUTRO administrador: recusa e NÃO envia convite", async () => {
  const { admin, calls } = fake({ orgs: [{ id: "o1" }], profiles: [{ id: "u-x", email: "outro@x.com", role: "owner", deleted_at: null }] });
  await assert.rejects(provision({ admin, email: EMAIL }), ProvisionError);
  assert.equal(calls.invite, 0);
  assert.equal(calls.profileInsert, 0);
});

test("mais de uma organização: recusa e NÃO envia convite", async () => {
  const { admin, calls } = fake({ orgs: [{ id: "o1" }, { id: "o2" }] });
  await assert.rejects(provision({ admin, email: EMAIL }), ProvisionError);
  assert.equal(calls.invite, 0);
});

test("primeiro provisionamento: convida, cria organização e perfil", async () => {
  const { admin, calls } = fake();
  const r = await provision({ admin, email: EMAIL });
  assert.equal(calls.invite, 1);
  assert.equal(calls.orgInsert, 1);
  assert.equal(calls.profileInsert, 1);
  assert.equal(r.invited, true);
});

test("segunda execução com o mesmo e-mail é idempotente: sem novo convite", async () => {
  const { admin, calls } = fake({
    orgs: [{ id: "o1" }],
    profiles: [{ id: `u-${EMAIL}`, email: EMAIL, role: "owner", is_active: true, organization_id: "o1", deleted_at: null }],
    users: [{ id: `u-${EMAIL}`, email: EMAIL }],
  });
  const r = await provision({ admin, email: EMAIL });
  assert.equal(calls.invite, 0);
  assert.equal(calls.profileInsert, 0);
  assert.equal(r.invited, false);
});

test("falha ao criar o perfil DEPOIS do convite: desfaz a conta criada nesta execução", async () => {
  const { admin, calls } = fake({ failProfileInsert: true });
  await assert.rejects(provision({ admin, email: EMAIL }), ProvisionError);
  assert.equal(calls.invite, 1);
  assert.deepEqual(calls.deleteUser, [`u-${EMAIL}`]);
});

test("falha tardia NÃO apaga conta que já existia antes da execução", async () => {
  const { admin, calls } = fake({ failProfileInsert: true, users: [{ id: "u-existente", email: EMAIL }] });
  await assert.rejects(provision({ admin, email: EMAIL }), ProvisionError);
  assert.equal(calls.invite, 0);
  assert.deepEqual(calls.deleteUser, []);
});
