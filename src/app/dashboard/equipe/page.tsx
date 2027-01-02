import { requireDashboardAccess } from "@/lib/access";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import RegistryNav from "../registry-nav";
import TeamRegistry from "./registry";

export const dynamic = "force-dynamic";

export default async function TeamPage() {
  const access = await requireDashboardAccess(["owner", "rh"]);
  const supabase = await createSupabaseServerClient();
  const { data: workers, error } = await supabase
    .from("workers")
    .select("id,full_name,email,phone,employment_type,job_title,is_active")
    .is("deleted_at", null)
    .order("full_name");

  return (
    <main className="dashboard-shell min-h-screen">
      <section className="dashboard-card">
        <p className="eyebrow">LV INTELLIGENCE · CADASTROS</p>
        <h1>Equipe e prestadores</h1>
        <RegistryNav canSeeCentral={false} canSeeRonda={false} canSeeRh canInvite={access.role === "owner"} />
        {error ? <p className="feedback error" role="alert">Não foi possível carregar a equipe.</p> : null}
        <TeamRegistry canInvite={access.role === "owner"} workers={workers ?? []} />
      </section>
    </main>
  );
}
