"use client";

import { useRouter } from "next/navigation";
import { FormEvent, useCallback, useEffect, useState } from "react";
import type { SupabaseClient } from "@supabase/supabase-js";
import { getRecoveryErrorMessage, getTotpFactorPlan, getTotpQrCodeSrc } from "@/lib/auth-flow";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

type LoginStep = "loading" | "login" | "mfa" | "recovery";
type TotpSetup = { factorId: string; challengeId: string; secret?: string; uri?: string; qrCode?: string };

function messageFromError(error: { message: string }) {
  if (error.message.includes("Invalid login credentials")) return "E-mail ou senha inválidos.";
  if (error.message.includes("Email logins are disabled")) {
    return "O login por e-mail está desabilitado no Supabase. Verifique a configuração do projeto.";
  }
  return "Não foi possível concluir a operação. Tente novamente.";
}

export default function Home() {
  const router = useRouter();
  const [supabase, setSupabase] = useState<SupabaseClient | null>(null);
  const [step, setStep] = useState<LoginStep>("loading");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [code, setCode] = useState("");
  const [totpSetup, setTotpSetup] = useState<TotpSetup | null>(null);
  const [enrolling, setEnrolling] = useState(false);
  const [notice, setNotice] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  const prepareMfa = useCallback(async (client: SupabaseClient) => {
    setError("");
    const assurance = await client.auth.mfa.getAuthenticatorAssuranceLevel();
    if (assurance.error) throw assurance.error;
    if (assurance.data.currentLevel === "aal2") {
      router.replace("/dashboard");
      return;
    }

    const { data: factorData, error: factorError } = await client.auth.mfa.listFactors();
    if (factorError) throw factorError;
    const { verified, staleUnverifiedIds } = getTotpFactorPlan(factorData.all);
    let factorId = verified?.id;
    let secret: string | undefined;
    let uri: string | undefined;
    let qrCode: string | undefined;

    if (!factorId) {
      for (const staleFactorId of staleUnverifiedIds) {
        const { error: removeError } = await client.auth.mfa.unenroll({ factorId: staleFactorId });
        if (removeError) throw removeError;
      }

      const { data: enrollment, error: enrollmentError } = await client.auth.mfa.enroll({
        factorType: "totp",
        friendlyName: "LV Intelligence",
      });
      if (enrollmentError) throw enrollmentError;
      factorId = enrollment.id;
      secret = enrollment.totp.secret;
      uri = enrollment.totp.uri;
      qrCode = enrollment.totp.qr_code;
      setEnrolling(true);
    } else {
      setEnrolling(false);
    }

    const { data: challenge, error: challengeError } = await client.auth.mfa.challenge({ factorId });
    if (challengeError) throw challengeError;
    setTotpSetup({ factorId, challengeId: challenge.id, secret, uri, qrCode });
    setStep("mfa");
  }, [router]);

  useEffect(() => {
    let active = true;
    try {
      const client = createSupabaseBrowserClient();
      setSupabase(client);
      if (new URLSearchParams(window.location.search).get("password") === "updated") {
        setNotice("Senha atualizada. Entre com sua nova senha.");
      }
      client.auth.getUser().then(async ({ data, error: authError }) => {
        if (!active) return;
        if (authError || !data.user) {
          setStep("login");
          return;
        }
        try {
          await prepareMfa(client);
        } catch (mfaError) {
          if (active) {
            setError(mfaError instanceof Error ? messageFromError(mfaError) : "Não foi possível iniciar a verificação 2FA.");
            setStep("login");
          }
        }
      });
    } catch {
      setError("Configure NEXT_PUBLIC_SUPABASE_URL e NEXT_PUBLIC_SUPABASE_ANON_KEY para habilitar o login.");
      setStep("login");
    }
    return () => {
      active = false;
    };
  }, [prepareMfa]);

  async function handleLogin(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!supabase) return;
    setBusy(true);
    setError("");
    setNotice("");
    const { error: signInError } = await supabase.auth.signInWithPassword({ email, password });
    if (signInError) {
      setError(messageFromError(signInError));
      setBusy(false);
      return;
    }
    try {
      await prepareMfa(supabase);
    } catch (mfaError) {
      setError(mfaError instanceof Error ? messageFromError(mfaError) : "Não foi possível iniciar a verificação 2FA.");
      setStep("login");
    }
    setBusy(false);
  }

  async function handleVerify(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!supabase || !totpSetup) return;
    setBusy(true);
    setError("");
    const { error: verifyError } = await supabase.auth.mfa.verify({
      factorId: totpSetup.factorId,
      challengeId: totpSetup.challengeId,
      code: code.replace(/\s/g, ""),
    });
    if (verifyError) {
      setError("Código inválido ou expirado. Confira o autenticador e tente novamente.");
      setBusy(false);
      return;
    }
    const assurance = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
    if (assurance.error || assurance.data.currentLevel !== "aal2") {
      setError("A confirmação não concluiu a autenticação de dois fatores. Tente novamente.");
      setBusy(false);
      return;
    }
    router.replace("/dashboard");
    router.refresh();
  }

  async function handleNewChallenge() {
    if (!supabase || !totpSetup) return;
    setBusy(true);
    setError("");
    const { data: challenge, error: challengeError } = await supabase.auth.mfa.challenge({
      factorId: totpSetup.factorId,
    });
    if (challengeError) {
      setError("Não foi possível gerar outro desafio. Tente novamente.");
    } else {
      setTotpSetup({ ...totpSetup, challengeId: challenge.id });
      setCode("");
    }
    setBusy(false);
  }

  async function handleRecovery(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!supabase) return;
    setBusy(true);
    setError("");
    const { error: recoveryError } = await supabase.auth.resetPasswordForEmail(email, {
      redirectTo: `${window.location.origin}/auth/callback?next=/reset-password`,
    });
    if (recoveryError) setError(getRecoveryErrorMessage(recoveryError));
    else setNotice("Se o e-mail estiver cadastrado, você receberá instruções para redefinir a senha.");
    setBusy(false);
  }

  return (
    <main className="auth-shell min-h-screen">
      <section className="auth-card" aria-labelledby="page-title">
        <div className="brand">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src="/logo-lv.svg" alt="" width={56} height={56} />
          <div>
            <p className="eyebrow">LV INTELLIGENCE</p>
            <h1 id="page-title">
              {step === "mfa" ? (enrolling ? "Ative a verificação em duas etapas" : "Confirme sua identidade")
                : step === "recovery" ? "Recuperar acesso" : "Acesse sua conta"}
            </h1>
          </div>
        </div>

        {step === "loading" && <p className="muted">Verificando sessão…</p>}

        {step === "login" && (
          <form className="form-stack" onSubmit={handleLogin}>
            <label htmlFor="email">E-mail</label>
            <input id="email" type="email" autoComplete="username" required value={email} onChange={(event) => setEmail(event.target.value)} />
            <label htmlFor="password">Senha</label>
            <div className="password-input-wrap">
              <input id="password" type={showPassword ? "text" : "password"} autoComplete="current-password" required value={password} onChange={(event) => setPassword(event.target.value)} />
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
            <button className="primary-button" type="submit" disabled={busy || !supabase}>{busy ? "Entrando…" : "Entrar"}</button>
            <button className="text-button" type="button" onClick={() => { setError(""); setNotice(""); setStep("recovery"); }}>
              Esqueci minha senha
            </button>
          </form>
        )}

        {step === "recovery" && (
          <form className="form-stack" onSubmit={handleRecovery}>
            <p className="muted">Informe o e-mail da conta. Se estiver cadastrado, enviaremos um link seguro para redefinir a senha.</p>
            <label htmlFor="recovery-email">E-mail</label>
            <input id="recovery-email" type="email" autoComplete="email" required value={email} onChange={(event) => setEmail(event.target.value)} />
            <button className="primary-button" type="submit" disabled={busy || !supabase}>{busy ? "Enviando…" : "Enviar link de recuperação"}</button>
            <button className="text-button" type="button" onClick={() => { setError(""); setNotice(""); setStep("login"); }}>Voltar ao login</button>
          </form>
        )}

        {step === "mfa" && totpSetup && (
          <form className="form-stack" onSubmit={handleVerify}>
            {enrolling ? (
              <div className="totp-instructions">
                <p>Adicione esta chave ao aplicativo autenticador da sua preferência. Não compartilhe o código.</p>
                <p><strong>Conta:</strong> {email || "sua conta LV Intelligence"}</p>
                <p><strong>Chave de configuração:</strong></p>
                <code className="secret-code">{totpSetup.secret}</code>
                <p className="muted">Depois, digite o código de 6 dígitos gerado pelo aplicativo para ativar o 2FA.</p>
              </div>
            ) : (
              <p className="muted">Digite o código de 6 dígitos do seu aplicativo autenticador.</p>
            )}
            {totpSetup.uri && enrolling && <details><summary>Configuração manual</summary><code className="uri-code">{totpSetup.uri}</code></details>}
            <label htmlFor="totp-code">Código de verificação</label>
            {getTotpQrCodeSrc(totpSetup.qrCode) && enrolling && (
              <img
                className="totp-qr"
                src={getTotpQrCodeSrc(totpSetup.qrCode) ?? undefined}
                alt="QR code para configurar o aplicativo autenticador"
                width={192}
                height={192}
              />
            )}
            <input id="totp-code" inputMode="numeric" autoComplete="one-time-code" pattern="[0-9]{6}" maxLength={6} required value={code} onChange={(event) => setCode(event.target.value.replace(/\D/g, ""))} />
            <button className="primary-button" type="submit" disabled={busy || !supabase}>{busy ? "Verificando…" : enrolling ? "Ativar e continuar" : "Confirmar e entrar"}</button>
            <button className="text-button" type="button" onClick={handleNewChallenge} disabled={busy}>Gerar novo desafio</button>
            <button className="text-button" type="button" onClick={async () => {
              if (!supabase) return;
              setBusy(true);
              const { error: signOutError } = await supabase.auth.signOut();
              if (signOutError) {
                setError("Não foi possível encerrar a sessão. Tente novamente.");
                setBusy(false);
                return;
              }
              setTotpSetup(null);
              setEnrolling(false);
              setStep("login");
              setBusy(false);
            }}>Cancelar e sair</button>
          </form>
        )}

        {error && <p className="feedback error" role="alert">{error}</p>}
        {notice && <p className="feedback success" role="status">{notice}</p>}
        <p className="footer-note">Acesso privado. Novas contas são criadas somente por convite.</p>
      </section>
    </main>
  );
}
