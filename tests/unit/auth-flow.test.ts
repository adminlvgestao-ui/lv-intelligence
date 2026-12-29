import { describe, expect, it } from "vitest";
import {
  canEnterDashboard,
  getAuthCallbackDestination,
  getRecoveryErrorMessage,
  getTotpFactorPlan,
  getTotpQrCodeSrc,
  parseAuthCallbackFragment,
} from "@/lib/auth-flow";

describe("parseAuthCallbackFragment", () => {
  it("accepts administrative invitations and defaults to password setup", () => {
    expect(parseAuthCallbackFragment("#type=invite&access_token=access&refresh_token=refresh", null)).toEqual({
      kind: "tokens",
      type: "invite",
      accessToken: "access",
      refreshToken: "refresh",
      destination: "/reset-password",
    });
  });

  it("accepts recovery links and only allows local destinations", () => {
    expect(parseAuthCallbackFragment("#type=recovery&access_token=access&refresh_token=refresh", "/")).toMatchObject({
      kind: "tokens",
      type: "recovery",
      destination: "/",
    });
  });

  it("rejects unsupported token types", () => {
    expect(parseAuthCallbackFragment("#type=magiclink&access_token=access&refresh_token=refresh", null)).toEqual({
      kind: "unsupported",
    });
  });

  it("rejects callbacks with a missing token", () => {
    expect(parseAuthCallbackFragment("#type=invite&access_token=access", null)).toEqual({ kind: "invalid" });
  });

  it("recognizes errors without returning sensitive provider details", () => {
    expect(parseAuthCallbackFragment("#error=access_denied&error_code=otp_expired&error_description=private", null)).toEqual({
      kind: "error",
    });
  });

  it("falls back safely when next is an external URL", () => {
    expect(getAuthCallbackDestination("https://example.com", "/reset-password")).toBe("/reset-password");
    expect(parseAuthCallbackFragment("#type=invite&access_token=a&refresh_token=r", "https://example.com")).toMatchObject({
      kind: "tokens",
      destination: "/reset-password",
    });
    expect(getAuthCallbackDestination("//example.com", "/")).toBe("/");
  });
});

describe("getRecoveryErrorMessage", () => {
  it("explains email rate limits without disclosing whether the account exists", () => {
    expect(getRecoveryErrorMessage({ code: "over_email_send_rate_limit" })).toContain("Aguarde");
    expect(getRecoveryErrorMessage({ message: "Too many requests: rate limit exceeded" })).toContain("Se o endereço estiver cadastrado");
  });

  it("keeps other recovery errors account-neutral", () => {
    expect(getRecoveryErrorMessage({ message: "unknown user" })).toContain("Se o endereço estiver cadastrado");
  });
});

describe("getTotpQrCodeSrc", () => {
  it("passes through Supabase SVG data URIs without encoding them twice", () => {
    const qrCode = "data:image/svg+xml;utf-8,%3Csvg%20xmlns%3D%22http%3A%2F%2Fwww.w3.org%2F2000%2Fsvg%22%3E%3C%2Fsvg%3E";
    const src = getTotpQrCodeSrc(qrCode);
    expect(src).toBe(qrCode);
    expect(decodeURIComponent(src!.split(",", 2)[1])).toContain("<svg");
  });

  it("encodes raw SVG as a browser-renderable image data URI", () => {
    const src = getTotpQrCodeSrc('<svg xmlns="http://www.w3.org/2000/svg"></svg>');
    expect(src).toMatch(/^data:image\/svg\+xml;charset=utf-8,/);
    expect(decodeURIComponent(src!.split(",", 2)[1])).toContain("<svg");
  });

  it("rejects values that are not SVG images", () => {
    expect(getTotpQrCodeSrc("otpauth://totp/example")).toBeNull();
  });
});

describe("getTotpFactorPlan", () => {
  it("uses an already verified TOTP factor and preserves it", () => {
    const result = getTotpFactorPlan([
      { id: "phone", factor_type: "phone", status: "verified" },
      { id: "totp-old", factor_type: "totp", status: "unverified" },
      { id: "totp-active", factor_type: "totp", status: "verified" },
    ]);

    expect(result).toEqual({
      verified: { id: "totp-active", factor_type: "totp", status: "verified" },
      staleUnverifiedIds: [],
    });
  });

  it("re-enrolls when only an unfinished TOTP factor exists", () => {
    const result = getTotpFactorPlan([
      { id: "phone", factor_type: "phone", status: "unverified" },
      { id: "totp-pending", factor_type: "totp", status: "unverified" },
    ]);

    expect(result).toEqual({ verified: undefined, staleUnverifiedIds: ["totp-pending"] });
  });
});

describe("canEnterDashboard", () => {
  it("requires a user and an aal2 session", () => {
    expect(canEnterDashboard("user-1", "aal2")).toBe(true);
    expect(canEnterDashboard(null, "aal2")).toBe(false);
    expect(canEnterDashboard("user-1", "aal1")).toBe(false);
    expect(canEnterDashboard("user-1", null)).toBe(false);
  });
});
