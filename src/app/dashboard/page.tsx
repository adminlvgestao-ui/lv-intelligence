import { createSupabaseServerClient } from "@/lib/supabase/server";
import { requireDashboardAccess } from "@/lib/access";
import type { UserRole } from "@/lib/auth-flow";
import LogoutButton from "./logout-button";
import RegistryNav from "./registry-nav";

export const dynamic = "force-dynamic";

const roleLabels: Record<UserRole, string> = {
  owner: "Dono",
  central: "Central",
  ronda: "Ronda",
  financeiro: "Financeiro",
  rh: "Recursos Humanos",
  funcionario: "Funcionário",
};

export default async function Dashboard() {
  const access = await requireDashboardAccess();
  const supabase = await createSupabaseServerClient();
  const { data: profile } = await supabase
    .from("profiles")
    .select("full_name,email")
    .eq("id", access.userId)
    .maybeSingle();
  const { data: counts, error: countsError } = await supabase.rpc("dashboard_summary");
  const canSeeCentral = access.role === "owner" || access.role === "central";
  const canSeeRonda = access.role === "owner" || access.role === "ronda";
  const canSeeRh = access.role === "owner" || access.role === "rh";
  const canInvite = access.role === "owner";

  return (
    <main className="dashboard-shell min-h-screen">
      <section className="dashboard-card">
        <div className="dashboard-heading">
          <div>
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img className="dashboard-logo" src="/logo-lv.svg" alt="LV Intelligence" width={52} height={52} />
            <p className="eyebrow">LV INTELLIGENCE · ÁREA PRIVADA</p>
            <h1>Bem-vindo{profile?.full_name ? `, ${profile.full_name}` : ""}</h1>
          </div>
          <LogoutButton />
        </div>
        <dl className="profile-details">
          <div><dt>Usuário</dt><dd>{profile?.full_name || profile?.email || access.email}</dd></div>
          <div><dt>Organização</dt><dd>{access.organizationName}</dd></div>
          <div><dt>Setor</dt><dd>{roleLabels[access.role]}</dd></div>
          <div><dt>Autenticação</dt><dd>Dois fatores confirmados</dd></div>
        </dl>
        {countsError ? (
          <p className="feedback error" role="alert">Não foi possível carregar os indicadores da sua área.</p>
        ) : access.role === "owner" && counts ? (
          <section aria-labelledby="summary-title">
            <h2 className="section-title" id="summary-title">Resumo da empresa</h2>
            <div className="summary-grid">
              <article className="summary-card"><span>Clientes</span><strong>{counts.clients ?? 0}</strong></article>
              <article className="summary-card"><span>Postos de serviço</span><strong>{counts.properties ?? 0}</strong></article>
              <article className="summary-card"><span>Funcionários e prestadores</span><strong>{counts.workers ?? 0}</strong></article>
            </div>
          </section>
        ) : null}
        <RegistryNav canSeeCentral={canSeeCentral} canSeeRonda={canSeeRonda} canSeeRh={canSeeRh} canInvite={canInvite} />
        <p className="muted">Acesso limitado ao setor atribuído; todos os dados permanecem isolados por empresa.</p>
      </section>
    </main>
  );
}
