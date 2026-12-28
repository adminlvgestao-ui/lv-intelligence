export type TotpFactor = {
  id: string;
  factor_type: string;
  status: string;
};

export function canEnterDashboard(userId: string | null | undefined, currentLevel: string | null | undefined) {
  return Boolean(userId) && currentLevel === "aal2";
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
