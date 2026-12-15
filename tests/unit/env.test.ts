import { describe, expect, it } from "vitest";
import { parsePublicEnv } from "@/lib/env";

describe("parsePublicEnv", () => {
  it("aceita variáveis públicas válidas", () => {
    const env = parsePublicEnv({
      NEXT_PUBLIC_SUPABASE_URL: "https://exemplo.supabase.co",
      NEXT_PUBLIC_SUPABASE_ANON_KEY: "a".repeat(40),
    });
    expect(env.NEXT_PUBLIC_SUPABASE_URL).toBe("https://exemplo.supabase.co");
  });

  it("rejeita variáveis ausentes", () => {
    expect(() => parsePublicEnv({})).toThrow();
  });

  it("rejeita URL inválida", () => {
    expect(() =>
      parsePublicEnv({ NEXT_PUBLIC_SUPABASE_URL: "não-é-url", NEXT_PUBLIC_SUPABASE_ANON_KEY: "a".repeat(40) }),
    ).toThrow();
  });

  it("não repassa chaves secretas mesmo que estejam no ambiente", () => {
    const env = parsePublicEnv({
      NEXT_PUBLIC_SUPABASE_URL: "https://exemplo.supabase.co",
      NEXT_PUBLIC_SUPABASE_ANON_KEY: "a".repeat(40),
      SUPABASE_SERVICE_ROLE_KEY: "segredo",
    } as Record<string, string>);
    expect(Object.keys(env)).not.toContain("SUPABASE_SERVICE_ROLE_KEY");
  });
});
