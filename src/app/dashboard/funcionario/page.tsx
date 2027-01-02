import Link from "next/link";
import { requireDashboardAccess } from "@/lib/access";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import RegistryNav from "../registry-nav";
import PunchControl from "./punch-control";

export const dynamic = "force-dynamic";

export default async function EmployeeArea() {
  const access = await requireDashboardAccess(["funcionario"]);
  const supabase = await createSupabaseServerClient();
  const [{ data: worker }, { data: notifications, error: notificationError }, { data: openShift, error: attendanceError }] = await Promise.all([
    supabase.from("workers").select("id,full_name").is("deleted_at", null).eq("is_active", true).maybeSingle(),
    supabase.from("worker_notifications").select("id,message,created_at,read_at").order("created_at", { ascending: false }).limit(20),
    supabase.from("attendance_entries").select("id,clock_in_at").is("clock_out_at", null).maybeSingle(),
  ]);
  const { data: assignmentRows } = worker
    ? await supabase.from("property_workers").select("property_id").eq("worker_id", worker.id).eq("is_active", true)
    : { data: [] };
  const propertyIds = (assignmentRows ?? []).map((assignment) => assignment.property_id);
  const { data: properties } = propertyIds.length > 0
    ? await supabase.from("properties").select("id,name,city,state,clients(name)").in("id", propertyIds).is("deleted_at", null)
    : { data: [] };

  return (
    <main className="dashboard-shell min-h-screen">
      <section className="dashboard-card">
        <p className="eyebrow">LV INTELLIGENCE · ÁREA DO FUNCIONÁRIO</p>
        <h1>Olá, {worker?.full_name ?? access.fullName ?? "Funcionário"}</h1>
        <RegistryNav canSeeCentral={false} canSeeRonda={false} canSeeRh={false} canInvite={false} canSeeEmployee />
        {worker
          ? <PunchControl organizationId={access.organizationId} workerId={worker.id} hasOpenShift={Boolean(openShift)} />
          : <p className="feedback error" role="alert">Seu cadastro de funcionário não foi encontrado. Peça ao dono para revisar o convite.</p>}
        {attendanceError ? <p className="feedback error" role="alert">Não foi possível verificar seu ponto.</p> : null}
        <section className="registry-list">
          <h2 className="section-title">Meus postos</h2>
          {(properties ?? []).length === 0 ? <p className="muted">Você ainda não está vinculado a um posto.</p> : (properties ?? []).map((property) => {
            const client = Array.isArray(property.clients) ? property.clients[0] : property.clients;
            return <article className="registry-item" key={property.id}>
              <h3>{property.name}</h3>
              <p>{client?.name ?? "Cliente"}{property.city ? ` · ${property.city}` : ""}{property.state ? ` / ${property.state}` : ""}</p>
            </article>;
          })}
        </section>
        <section className="registry-list">
          <h2 className="section-title">Notificações internas</h2>
          {notificationError ? <p className="feedback error" role="alert">Não foi possível carregar as notificações.</p> : null}
          {(notifications ?? []).length === 0 ? <p className="muted">Você não tem notificações.</p> : (notifications ?? []).map((notification) => (
            <article className="registry-item" key={notification.id}>
              <p>{notification.message}</p>
              <span className="muted">{new Date(notification.created_at).toLocaleString("pt-BR")}{notification.read_at ? " · lida" : " · nova"}</span>
            </article>
          ))}
        </section>
        <p className="muted">Para consultar alertas e registrar ocorrências, <Link className="text-lv-accent underline" href="/dashboard/postos">abra a área de postos</Link>.</p>
      </section>
    </main>
  );
}
