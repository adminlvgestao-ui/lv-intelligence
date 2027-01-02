import { describe, expect, it } from "vitest";
import { readdirSync, readFileSync, statSync } from "node:fs";
import path from "node:path";
import nextConfig from "../../next.config.mjs";
import { clientServices } from "../../src/lib/services";

const root = process.cwd();

function walk(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const full = path.join(dir, name);
    return statSync(full).isDirectory() ? walk(full) : [full];
  });
}

describe("segredos fora do código do navegador", () => {
  const sourceFiles = walk(path.join(root, "src")).filter((f) => /\.(ts|tsx|js|jsx|css)$/.test(f));
  const browserFiles = sourceFiles.filter((f) =>
    !f.endsWith(path.join("lib", "supabase", "admin.ts"))
    && !f.endsWith(path.join("app", "api", "team", "invite", "route.ts")),
  );

  it("nenhum código de navegador referencia chaves secretas", () => {
    const offenders = browserFiles.filter((f) =>
      /SUPABASE_SERVICE_ROLE_KEY|ANTHROPIC_API_KEY|sb_secret_/.test(readFileSync(f, "utf8")),
    );
    expect(offenders).toEqual([]);
  });

  it("cliente administrativo é exclusivo do servidor", () => {
    const adminClient = readFileSync(path.join(root, "src/lib/supabase/admin.ts"), "utf8");
    const invitationRoute = readFileSync(path.join(root, "src/app/api/team/invite/route.ts"), "utf8");
    expect(adminClient).toContain('import "server-only"');
    expect(adminClient).toContain("process.env.SUPABASE_SERVICE_ROLE_KEY");
    expect(invitationRoute).toContain('import { createSupabaseAdminClient } from "@/lib/supabase/admin"');
  });

  it("convites exigem dono ativo e sessão aal2", () => {
    const invitationRoute = readFileSync(path.join(root, "src/app/api/team/invite/route.ts"), "utf8");
    expect(invitationRoute).toContain("assurance.currentLevel !== \"aal2\"");
    expect(invitationRoute).toContain('profile.role !== "owner"');
    expect(invitationRoute).toContain('["central", "ronda", "financeiro", "rh", "funcionario"]');
  });

  it("marca LV Intelligence com escudo azul e circuito verde-água em SVG leve", () => {
    const logoPath = path.join(root, "public/logo-lv.svg");
    const logo = readFileSync(logoPath, "utf8");
    expect(statSync(logoPath).size).toBeLessThan(2048);
    expect(logo).toContain("#0B1F33");
    expect(logo).toContain("#22D3C5");
    expect(logo).toContain("#1E6FD9");
    expect(logo).not.toMatch(/#D4AF37|Federal Monitoramento|LV Segurança/i);
  });

  it(".env.example não coloca segredos em variáveis NEXT_PUBLIC_", () => {
    const lines = readFileSync(path.join(root, ".env.example"), "utf8").split("\n");
    const bad = lines.filter((l) => /^NEXT_PUBLIC_.*(SECRET|SERVICE|PRIVATE|ANTHROPIC)/i.test(l));
    expect(bad).toEqual([]);
  });

  it(".gitignore impede o envio de arquivos .env", () => {
    const ignore = readFileSync(path.join(root, ".gitignore"), "utf8");
    expect(ignore).toMatch(/^\.env$/m);
    expect(ignore).toMatch(/^\.env\.\*$/m);
  });

  it("não oferece cadastro público e mantém o signup desabilitado", () => {
    const login = readFileSync(path.join(root, "src/app/page.tsx"), "utf8");
    const authConfig = readFileSync(path.join(root, "supabase/config.toml"), "utf8");
    expect(login).not.toMatch(/auth\.signUp\s*\(/);
    expect(authConfig).toMatch(/^enable_signup = false$/m);
    expect(readFileSync(path.join(root, "supabase/migrations/20260101000006_roles_and_base_registries.sql"), "utf8"))
      .toContain("auth.role(), '') <> 'service_role'");
  });
});

describe("controles para mostrar e ocultar senha", () => {
  it("começam ocultos e usam botões acessíveis que não enviam formulários", () => {
    const login = readFileSync(path.join(root, "src/app/page.tsx"), "utf8");
    const reset = readFileSync(path.join(root, "src/app/reset-password/page.tsx"), "utf8");
    for (const source of [login, reset]) {
      expect(source).toMatch(/useState\(false\)/);
      expect(source).toMatch(/type=\{show(?:Confirm)?Password \? "text" : "password"\}/);
      expect(source).toMatch(/type="button"[\s\S]*?aria-label=\{show(?:Confirm)?Password \? "Ocultar senha" : "Mostrar senha"\}/);
    }
    expect(reset.match(/aria-label=\{show(?:Confirm)?Password \? "Ocultar senha" : "Mostrar senha"\}/g)).toHaveLength(2);
  });
});

describe("organização operacional", () => {
  const operationalSql = readFileSync(
    path.join(root, "supabase/migrations/20260101000007_operational_organization.sql"),
    "utf8",
  );
  const accessSql = readFileSync(
    path.join(root, "supabase/migrations/20260101000006_roles_and_base_registries.sql"),
    "utf8",
  );

  it("mantém as seis categorias de serviço sincronizadas com a migration", () => {
    const values = ["ronda", "monitoramento", "escolta", "posto_fixo", "evento_extra", "projeto_seguranca"];
    expect(clientServices.map((service) => service.value)).toEqual(values);
    for (const value of values) expect(operationalSql).toContain(`'${value}'`);
  });

  it("protege ponto, alertas e escalas com RLS e contexto de funcionário", () => {
    for (const table of ["property_workers", "service_extras", "extra_assignments", "worker_notifications", "post_occurrences", "attendance_entries"]) {
      expect(operationalSql).toMatch(new RegExp(`alter table public\\.${table} enable row level security`));
    }
    expect(operationalSql).toContain("private.user_org_id()");
    expect(accessSql).toContain("coalesce((select auth.jwt()) ->> 'aal', '') = 'aal2'");
    expect(operationalSql).toContain("private.worker_assigned_to_property(property_id)");
    expect(operationalSql).toContain("grant select on table public.attendance_entries to authenticated");
    expect(operationalSql).toContain("attendance_one_open_shift_per_worker");
    expect(operationalSql).toContain("set public = false");
    expect(operationalSql).toContain("array['image/jpeg','image/png','image/webp']");
    expect(operationalSql).toContain("public.punch_worker");
    expect(operationalSql).toContain("private.notify_extra_assignment");
  });
});

describe("cabeçalhos HTTP de segurança", () => {
  it("são aplicados a todas as rotas", async () => {
    const rules = await nextConfig.headers!();
    const all = rules.find((r) => r.source === "/:path*");
    expect(all).toBeDefined();
    const names = all!.headers.map((h) => h.key);
    expect(names).toEqual(
      expect.arrayContaining([
        "X-Frame-Options",
        "X-Content-Type-Options",
        "Referrer-Policy",
        "Strict-Transport-Security",
        "Permissions-Policy",
      ]),
    );
  });

  it("não expõe o cabeçalho X-Powered-By", () => {
    expect(nextConfig.poweredByHeader).toBe(false);
  });
});
