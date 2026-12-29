import { describe, expect, it } from "vitest";
import { readdirSync, readFileSync, statSync } from "node:fs";
import path from "node:path";
import nextConfig from "../../next.config.mjs";

const root = process.cwd();

function walk(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const full = path.join(dir, name);
    return statSync(full).isDirectory() ? walk(full) : [full];
  });
}

describe("segredos fora do código do navegador", () => {
  const sourceFiles = walk(path.join(root, "src")).filter((f) => /\.(ts|tsx|js|jsx|css)$/.test(f));

  it("nenhum arquivo de src/ referencia chaves secretas", () => {
    const offenders = sourceFiles.filter((f) =>
      /SERVICE_ROLE|ANTHROPIC_API_KEY|sb_secret_/.test(readFileSync(f, "utf8")),
    );
    expect(offenders).toEqual([]);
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
