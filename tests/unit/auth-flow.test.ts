import { describe, expect, it } from "vitest";
import { canEnterDashboard, getTotpFactorPlan } from "@/lib/auth-flow";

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
