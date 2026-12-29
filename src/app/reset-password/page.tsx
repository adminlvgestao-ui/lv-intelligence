"use client";

import { FormEvent, useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

export default function ResetPassword() {
  const router = useRouter();
  const [supabase, setSupabase] = useState<ReturnType<typeof createSupabaseBrowserClient> | null>(null);
  const [password, setPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [showConfirmPassword, setShowConfirmPassword] = useState(false);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    try {
      const client = createSupabaseBrowserClient();
      setSupabase(client);
      client.auth.getUser().then(({ data, error: authError }) => {
        if (authError || !data.user) router.replace("/");
      });
    } catch {
      setError("Configure as variáveis públicas do Supabase para redefinir a senha.");
    }
  }, [router]);

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!supabase) return;
    if (password.length < 12) {
      setError("A senha deve ter pelo menos 12 caracteres.");
      return;
    }
    if (!/[a-z]/.test(password) || !/[A-Z]/.test(password) || !/\d/.test(password) || !/[^A-Za-z0-9]/.test(password)) {
      setError("Inclua letras maiúsculas e minúsculas, números e símbolos.");
      return;
    }
    if (password !== confirmPassword) {
      setError("As senhas não conferem.");
      return;
    }
    setBusy(true);
    setError("");
    const { error: updateError } = await supabase.auth.updateUser({ password });
    if (updateError) {
      setError("Não foi possível atualizar a senha. Solicite um novo link de recuperação.");
      setBusy(false);
      return;
    }
    const { error: signOutError } = await supabase.auth.signOut();
    if (signOutError) {
      setError("A senha foi alterada, mas não foi possível encerrar a sessão. Saia e entre novamente.");
      setBusy(false);
      return;
    }
    router.replace("/?password=updated");
    router.refresh();
  }

  return (
    <main className="auth-shell min-h-screen">
      <section className="auth-card">
        <p className="eyebrow">LV INTELLIGENCE</p>
        <h1>Defina uma nova senha</h1>
        <form className="form-stack" onSubmit={handleSubmit}>
          <label htmlFor="new-password">Nova senha</label>
          <div className="password-input-wrap">
            <input id="new-password" type={showPassword ? "text" : "password"} autoComplete="new-password" minLength={12} required value={password} onChange={(event) => setPassword(event.target.value)} />
            <button
              className="password-toggle"
              type="button"
              aria-label={showPassword ? "Ocultar senha" : "Mostrar senha"}
              aria-pressed={showPassword}
              onClick={() => setShowPassword((visible) => !visible)}
            >
              <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8">
                <path d="M2.5 12s3.4-6 9.5-6 9.5 6 9.5 6-3.4 6-9.5 6-9.5-6-9.5-6Z" />
                <circle cx="12" cy="12" r="2.5" />
                {showPassword && <path d="m4 4 16 16" />}
              </svg>
            </button>
          </div>
          <label htmlFor="confirm-password">Confirme a nova senha</label>
          <div className="password-input-wrap">
            <input id="confirm-password" type={showConfirmPassword ? "text" : "password"} autoComplete="new-password" minLength={12} required value={confirmPassword} onChange={(event) => setConfirmPassword(event.target.value)} />
            <button
              className="password-toggle"
              type="button"
              aria-label={showConfirmPassword ? "Ocultar senha" : "Mostrar senha"}
              aria-pressed={showConfirmPassword}
              onClick={() => setShowConfirmPassword((visible) => !visible)}
            >
              <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8">
                <path d="M2.5 12s3.4-6 9.5-6 9.5 6 9.5 6-3.4 6-9.5 6-9.5-6-9.5-6Z" />
                <circle cx="12" cy="12" r="2.5" />
                {showConfirmPassword && <path d="m4 4 16 16" />}
              </svg>
            </button>
          </div>
          <button className="primary-button" type="submit" disabled={busy || !supabase}>{busy ? "Salvando…" : "Salvar nova senha"}</button>
        </form>
        {error && <p className="feedback error" role="alert">{error}</p>}
      </section>
    </main>
  );
}
