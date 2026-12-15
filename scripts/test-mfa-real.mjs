// Teste do fluxo REAL de MFA (TOTP) contra o Supabase LOCAL (GoTrue de verdade):
//   login por senha (aal1) -> cadastro do fator TOTP -> desafio -> código errado é recusado ->
//   código correto -> o GoTrue emite um JWT aal2 -> o banco passa a entregar os dados.
// Usa um usuário DESCARTÁVEL de teste (senha aleatória só em memória, nunca impressa).
// NÃO é o administrador real e NUNCA deve rodar contra produção (travado em localhost).
import { randomBytes } from "node:crypto";
import { base32Decode, totp } from "./lib/totp.mjs";

const url = process.env.SUPABASE_URL;
const anon = process.env.SUPABASE_ANON_KEY;
const service = process.env.SUPABASE_SERVICE_ROLE_KEY;

if (!url || !anon || !service) {
  console.error("RECUSADO: defina SUPABASE_URL, SUPABASE_ANON_KEY e SUPABASE_SERVICE_ROLE_KEY (ambiente local).");
  process.exit(2);
}
const host = new URL(url).hostname;
if (!["127.0.0.1", "localhost"].includes(host)) {
  console.error(`RECUSADO: este teste só roda contra o Supabase LOCAL (host recebido: ${host}).`);
  process.exit(2);
}

const { createClient } = await import("@supabase/supabase-js"); // só após as travas acima
const opts = { auth: { autoRefreshToken: false, persistSession: false } };
const admin = createClient(url, service, opts);
const user = createClient(url, anon, opts);

let failures = 0;
function check(ok, desc) {
  console.log(`${ok ? "PASS" : "FAIL"}  ${desc}`);
  if (!ok) failures++;
}
const aalOf = (token) => JSON.parse(Buffer.from(token.split(".")[1], "base64url").toString()).aal;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const email = `mfa-${Date.now()}@teste.local`;
const password = randomBytes(12).toString("base64url") + "aA1#x!";

// --- Preparação (service_role): usuário, organização, perfil e dados de duas organizações ---
const created = await admin.auth.admin.createUser({ email, password, email_confirm: true });
if (created.error) { console.error("Falha ao criar usuário de teste:", created.error.message); process.exit(1); }
const userId = created.data.user.id;
const org1 = (await admin.from("organizations").insert({ name: "Org Teste MFA" }).select("id").single()).data.id;
const org2 = (await admin.from("organizations").insert({ name: "Org Teste MFA (outra)" }).select("id").single()).data.id;
const prof = await admin.from("profiles").insert({ id: userId, organization_id: org1, email, role: "owner" });
if (prof.error) { console.error("Falha ao criar perfil:", prof.error.message); process.exit(1); }
await admin.from("clients").insert({ organization_id: org1, name: "Cliente MFA" });
await admin.from("clients").insert({ organization_id: org2, name: "Cliente de outra organização" });

// --- 1) Login por senha: sessão aal1 ---
const login = await user.auth.signInWithPassword({ email, password });
check(!login.error && !!login.data.session, "login por e-mail e senha funciona");
const aal1Token = login.data.session.access_token;
check(aalOf(aal1Token) === "aal1", "JWT emitido após a senha é aal1");

let rows = await user.from("clients").select("id");
check(!rows.error && rows.data.length === 0, "com sessão aal1 o banco NÃO entrega dados (RLS exige aal2)");
const ins1 = await user.from("clients").insert({ organization_id: org1, name: "Tentativa sem 2FA" });
check(!!ins1.error, "com sessão aal1 a gravação é recusada");

// --- 2) Cadastro do fator TOTP ---
const enroll = await user.auth.mfa.enroll({ factorType: "totp", friendlyName: "teste-automatizado" });
check(!enroll.error && !!enroll.data?.totp?.secret, "cadastro do fator TOTP devolve segredo");
const factorId = enroll.data.id;
const key = base32Decode(enroll.data.totp.secret);

// --- 3) Código errado é recusado ---
const ch1 = await user.auth.mfa.challenge({ factorId });
const bad = await user.auth.mfa.verify({ factorId, challengeId: ch1.data.id, code: "000000" });
check(!!bad.error, "código TOTP incorreto é recusado");
rows = await user.from("clients").select("id");
check(rows.data.length === 0, "após código errado continua sem acesso aos dados");

// --- 4) Código correto: o GoTrue emite JWT aal2 ---
async function verifyWithCurrentCode() {
  const ch = await user.auth.mfa.challenge({ factorId });
  const code = totp(key, Math.floor(Date.now() / 1000));
  return user.auth.mfa.verify({ factorId, challengeId: ch.data.id, code });
}
let ok = await verifyWithCurrentCode();
if (ok.error) { await sleep(31000); ok = await verifyWithCurrentCode(); } // tolerância de virada de janela
check(!ok.error, "código TOTP correto é aceito");
const aal2Token = ok.data?.access_token;
check(!!aal2Token && aalOf(aal2Token) === "aal2", "JWT emitido pelo GoTrue após o TOTP é aal2");
const lvl = await user.auth.mfa.getAuthenticatorAssuranceLevel();
check(lvl.data?.currentLevel === "aal2", "nível de garantia da sessão é aal2");

// --- 5) Com aal2 o banco entrega apenas os dados da própria organização ---
rows = await user.from("clients").select("name");
check(!rows.error && rows.data.length === 1 && rows.data[0].name === "Cliente MFA", "com aal2 só os dados da própria organização são visíveis");
const ins2 = await user.from("clients").insert({ organization_id: org1, name: "Cliente criado com 2FA" });
check(!ins2.error, "com aal2 a gravação na própria organização funciona");
const ins3 = await user.from("clients").insert({ organization_id: org2, name: "Invasão" });
check(!!ins3.error, "com aal2 a gravação em outra organização é recusada");

// --- 6) O token antigo (aal1) continua sem acesso ---
const old = createClient(url, anon, { ...opts, global: { headers: { Authorization: `Bearer ${aal1Token}` } } });
rows = await old.from("clients").select("id");
check(!rows.error && rows.data.length === 0, "o token aal1 anterior continua sem acesso aos dados");

// --- 7) Novo login exige novamente o segundo fator ---
await user.auth.signOut();
const again = await user.auth.signInWithPassword({ email, password });
check(aalOf(again.data.session.access_token) === "aal1", "novo login por senha volta a ser aal1");
const next = await user.auth.mfa.getAuthenticatorAssuranceLevel();
check(next.data?.nextLevel === "aal2", "o sistema informa que o próximo nível exigido é aal2");
rows = await user.from("clients").select("id");
check(rows.data.length === 0, "após novo login, sem o segundo fator, não há acesso aos dados");

console.log(failures === 0 ? "\nOK: fluxo real de MFA validado no Supabase local." : `\nFALHOU: ${failures} verificação(ões).`);
process.exit(failures === 0 ? 0 : 1);
