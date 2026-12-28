"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

export default function AuthCallback() {
  const router = useRouter();
  const [error, setError] = useState("");
  const started = useRef(false);

  useEffect(() => {
    if (started.current) return;
    started.current = true;
    let active = true;
    const params = new URLSearchParams(window.location.search);
    const code = params.get("code");
    const next = params.get("next") === "/reset-password" ? "/reset-password" : "/";
    if (!code) {
      setError("O link está incompleto ou expirou. Solicite um novo e-mail de recuperação.");
      return;
    }
    try {
      const supabase = createSupabaseBrowserClient();
      supabase.auth.exchangeCodeForSession(code).then(({ error: exchangeError }) => {
        if (!active) return;
        if (exchangeError) setError("O link expirou ou já foi usado. Solicite um novo e-mail de recuperação.");
        else router.replace(next);
      });
    } catch {
      setError("Não foi possível conectar ao Supabase. Verifique as variáveis públicas de ambiente.");
    }
    return () => {
      active = false;
    };
  }, [router]);

  return (
    <main className="auth-shell min-h-screen">
      <section className="auth-card">
        <p className="eyebrow">LV INTELLIGENCE</p>
        <h1>{error ? "Não foi possível validar o link" : "Validando seu link seguro…"}</h1>
        {error && <><p className="feedback error" role="alert">{error}</p><Link className="text-button" href="/">Voltar ao login</Link></>}
      </section>
    </main>
  );
}
