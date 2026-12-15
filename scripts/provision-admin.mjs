// Provisionamento seguro do PRIMEIRO administrador do LV Intelligence.
//  - Não cria nem imprime senhas: o administrador define a própria senha pelo link de convite.
//  - Não habilita cadastro público.
//  - Idempotente e à prova de recusa: verifica tudo ANTES de convidar (ver scripts/lib/provision.mjs).
// Variáveis: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, ADMIN_EMAIL, [ORG_NAME], [SITE_URL]
import { provision } from "./lib/provision.mjs";

function fail(msg) {
  console.error(`ERRO: ${msg}`);
  process.exit(1);
}

const url = process.env.SUPABASE_URL;
const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
const email = (process.env.ADMIN_EMAIL || "").trim().toLowerCase();

if (!url || !key || !email) fail("Defina SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY e ADMIN_EMAIL.");
if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) fail("ADMIN_EMAIL inválido.");

const { createClient } = await import("@supabase/supabase-js");
const admin = createClient(url, key, { auth: { autoRefreshToken: false, persistSession: false } });

try {
  await provision({
    admin,
    email,
    orgName: (process.env.ORG_NAME || "LV Intelligence").trim(),
    siteUrl: (process.env.SITE_URL || "http://localhost:3000").trim(),
    log: (m) => console.log(m),
  });
  console.log(`OK: administrador provisionado (${email}).`);
} catch (err) {
  fail(err.message);
}
