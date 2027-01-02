import "server-only";

import { redirect } from "next/navigation";
import { canEnterDashboard, type UserRole } from "@/lib/auth-flow";
import { createSupabaseServerClient } from "@/lib/supabase/server";

export type DashboardAccess = {
  userId: string;
  organizationId: string;
  role: UserRole;
  fullName: string | null;
  email: string;
  organizationName: string;
};

export async function requireDashboardAccess(allowedRoles?: readonly UserRole[]): Promise<DashboardAccess> {
  const supabase = await createSupabaseServerClient();
  const { data: userData, error: userError } = await supabase.auth.getUser();
  if (userError || !userData.user) redirect("/");

  const { data: assurance, error: assuranceError } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
  if (assuranceError || !canEnterDashboard(userData.user.id, assurance.currentLevel)) redirect("/");

  const { data: profile, error: profileError } = await supabase
    .from("profiles")
    .select("organization_id,role,full_name,email,organizations(name)")
    .eq("id", userData.user.id)
    .maybeSingle();

  if (profileError || !profile) redirect("/");
  if (allowedRoles && !allowedRoles.includes(profile.role as UserRole)) redirect("/dashboard");

  const organization = Array.isArray(profile.organizations) ? profile.organizations[0] : profile.organizations;
  return {
    userId: userData.user.id,
    organizationId: profile.organization_id,
    role: profile.role as UserRole,
    fullName: profile.full_name,
    email: profile.email,
    organizationName: organization?.name || "Organização",
  };
}
