export type TotpFactor = {
  id: string;
  factor_type: string;
  status: string;
};

export type UserRole = "owner" | "central" | "ronda" | "financeiro" | "rh" | "funcionario";

export function canEnterDashboard(userId: string | null | undefined, currentLevel: string | null | undefined) {
  return Boolean(userId) && currentLevel === "aal2";
}

export type AuthCallbackFragment =
  | { kind: "tokens"; type: "invite" | "recovery"; accessToken: string; refreshToken: string; destination: string }
  | { kind: "error" }
  | { kind: "invalid" }
  | { kind: "unsupported" };

export function getAuthCallbackDestination(next: string | null, fallback: "/" | "/reset-password") {
  return next === "/" || next === "/reset-password" ? next : fallback;
}

export function parseAuthCallbackFragment(fragment: string, next: string | null): AuthCallbackFragment {
  const params = new URLSearchParams(fragment.startsWith("#") ? fragment.slice(1) : fragment);
  if (params.has("error") || params.has("error_code") || params.has("error_description")) {
    return { kind: "error" };
  }

  const type = params.get("type");
  if (type !== "invite" && type !== "recovery") return { kind: "unsupported" };

  const accessToken = params.get("access_token");
  const refreshToken = params.get("refresh_token");
  if (!accessToken || !refreshToken) return { kind: "invalid" };

  return {
    kind: "tokens",
    type,
    accessToken,
    refreshToken,
    destination: getAuthCallbackDestination(next, "/reset-password"),
  };
}

export function getRecoveryErrorMessage(error: { code?: string; message?: string }) {
  const details = `${error.code ?? ""} ${error.message ?? ""}`.toLowerCase();
  if (details.includes("over_email_send_rate_limit") || details.includes("rate limit") || details.includes("too many")) {
    return "Muitos e-mails foram solicitados. Aguarde antes de tentar novamente. Se o endereço estiver cadastrado, você receberá instruções.";
  }
  return "Não foi possível enviar agora. Se o endereço estiver cadastrado, você receberá instruções para redefinir a senha. Tente novamente mais tarde.";
}

export function getTotpQrCodeSrc(qrCode: string | null | undefined): string | null {
  if (!qrCode) return null;

  const value = qrCode.trim();
  if (value.startsWith("<svg")) {
    return `data:image/svg+xml;charset=utf-8,${encodeURIComponent(value)}`;
  }

  const dataUriMatch = value.match(/^(data:image\/svg\+xml(?:;[^,]*)?),(.*)$/is);
  if (!dataUriMatch) return null;

  const [, prefix, payload] = dataUriMatch;
  if (payload.startsWith("<")) return `${prefix},${encodeURIComponent(payload)}`;
  return value;
}

export function getTotpFactorPlan(factors: readonly TotpFactor[]) {
  const verified = factors.find((factor) => factor.factor_type === "totp" && factor.status === "verified");
  if (verified) return { verified, staleUnverifiedIds: [] as string[] };

  return {
    verified: undefined,
    staleUnverifiedIds: factors
      .filter((factor) => factor.factor_type === "totp" && factor.status === "unverified")
      .map((factor) => factor.id),
  };
}
