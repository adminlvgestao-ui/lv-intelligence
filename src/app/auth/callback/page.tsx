"use client";

import { useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { getAuthCallbackDestination, parseAuthCallbackFragment } from "@/lib/auth-flow";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

export default function AuthCallback() {
  const router = useRouter();
  const [error, setError] = useState("");
  const started = useRef(false);

  useEffect(() => {
    if (started.current) return;
    started.current = true;
    let active = true;
    async function validateLink() {
      const params = new URLSearchParams(window.location.search);
      const code = params.get("code");
      const supabase = createSupabaseBrowserClient();

      if (code) {
        const { error: exchangeError } = await supabase.auth.exchangeCodeForSession(code);
        if (!active) return;
        if (exchangeError) setError("O link expirou ou já foi usado. Solicite um novo e-mail.");
        else router.replace(getAuthCallbackDestination(params.get("next"), "/"));
        return;
      }

      const fragment = window.location.hash;
      if (fragment) window.history.replaceState(window.history.state, "", window.location.pathname);
      const result = parseAuthCallbackFragment(fragment, params.get("next"));
      if (result.kind === "error") {
        if (active) setError("O link expirou ou não é mais válido. Solicite um novo e-mail.");
        return;
      }
      if (result.kind !== "tokens") {
        if (active) setError("O link está incompleto ou expirou. Solicite um novo e-mail.");
        return;
      }

      const { error: sessionError } = await supabase.auth.setSession({
        access_token: result.accessToken,
        refresh_token: result.refreshToken,
      });
      if (!active) return;
      if (sessionError) setError("O link expirou ou já foi usado. Solicite um novo e-mail.");
      else router.replace(result.destination);
    }

    validateLink().catch(() => {
      if (active) setError("Não foi possível validar o link. Verifique sua conexão e solicite um novo e-mail.");
    });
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
