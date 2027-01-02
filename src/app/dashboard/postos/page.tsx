import { requireDashboardAccess } from "@/lib/access";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import RegistryNav from "../registry-nav";
import PostRegistry from "./registry";

export const dynamic = "force-dynamic";

export default async function PostsPage() {
  const access = await requireDashboardAccess(["owner", "central", "ronda", "funcionario"]);
  const supabase = await createSupabaseServerClient();
  const canCreate = access.role === "owner" || access.role === "central";
  const [{ data: properties, error }, { data: clients }, { data: workers }, { data: assignments }, { data: extras, error: extrasError }, { data: extraAssignments }, { data: occurrences, error: occurrencesError }] = await Promise.all([
    supabase
      .from("properties")
      .select("id,client_id,name,property_type,city,state,characteristics,photo_path,clients(name,services)")
      .is("deleted_at", null)
      .order("name"),
    canCreate
      ? supabase.from("clients").select("id,name,services").is("deleted_at", null).order("name")
      : Promise.resolve({ data: [], error: null }),
    access.role === "owner" || access.role === "funcionario"
      ? supabase.from("workers").select("id,full_name").is("deleted_at", null).eq("is_active", true)
      : Promise.resolve({ data: [], error: null }),
    access.role === "owner"
      ? supabase.from("property_workers").select("property_id,worker_id,is_active")
      : Promise.resolve({ data: [], error: null }),
    supabase.from("service_extras").select("id,client_id,property_id,service_date,start_time,end_time,status").gte("service_date", new Date().toISOString().slice(0, 10)).eq("status", "agendado").is("deleted_at", null).order("service_date").order("start_time").limit(30),
    supabase.from("extra_assignments").select("extra_id,worker_id"),
    supabase.from("post_occurrences").select("id,property_id,title,details,occurred_at").order("occurred_at", { ascending: false }).limit(50),
  ]);
  const propertiesWithPhotos = await Promise.all((properties ?? []).map(async (property) => {
    if (!property.photo_path) return { ...property, photo_url: null };
    const { data: photo, error: photoError } = await supabase.storage
      .from("project-files")
      .createSignedUrl(property.photo_path, 300);
    return { ...property, photo_url: photoError ? null : photo.signedUrl };
  }));
  const { data: clientsById } = await supabase.from("clients").select("id,name").is("deleted_at", null);
  const { data: propertiesById } = await supabase.from("properties").select("id,name").is("deleted_at", null);
  const clientNames = Object.fromEntries((clientsById ?? []).map((client) => [client.id, client.name]));
  const propertyNames = Object.fromEntries((propertiesById ?? []).map((property) => [property.id, property.name]));
  const workersById = Object.fromEntries((workers ?? []).map((worker) => [worker.id, worker.full_name]));
  const extrasWithLabels = (extras ?? []).map((extra) => ({
    ...extra,
    client_name: clientNames[extra.client_id] ?? "Cliente",
    property_name: propertyNames[extra.property_id] ?? "Posto",
    workers: (extraAssignments ?? [])
      .filter((assignment) => assignment.extra_id === extra.id)
      .map((assignment) => workersById[assignment.worker_id])
      .filter((name): name is string => Boolean(name)),
  }));
  const occurrencesWithLabels = (occurrences ?? []).map((occurrence) => ({
    ...occurrence,
    property_name: propertyNames[occurrence.property_id] ?? "Posto",
  }));

  return (
    <main className="dashboard-shell min-h-screen">
      <section className="dashboard-card">
        <p className="eyebrow">LV INTELLIGENCE · CADASTROS</p>
        <h1>Empreendimentos e postos</h1>
        <RegistryNav canSeeCentral={access.role === "owner" || access.role === "central"} canSeeRonda={access.role === "owner" || access.role === "ronda"} canSeeRh={false} canInvite={access.role === "owner"} />
        {error ? <p className="feedback error" role="alert">Não foi possível carregar os postos.</p> : null}
        {extrasError || occurrencesError ? <p className="feedback error" role="alert">Não foi possível carregar a agenda ou os alertas.</p> : null}
        <PostRegistry
          organizationId={access.organizationId}
          userId={access.userId}
          role={access.role}
          clients={clients ?? []}
          properties={propertiesWithPhotos}
          workers={workers ?? []}
          assignments={assignments ?? []}
          extras={extrasWithLabels}
          occurrences={occurrencesWithLabels}
        />
      </section>
    </main>
  );
}
