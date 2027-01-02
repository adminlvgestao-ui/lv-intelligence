import { requireDashboardAccess } from "@/lib/access";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import RegistryNav from "../registry-nav";
import CustomerRegistry from "./registry";

export const dynamic = "force-dynamic";

export default async function CustomersPage() {
  const access = await requireDashboardAccess(["owner", "central", "ronda", "funcionario"]);
  const supabase = await createSupabaseServerClient();
  const { data: clientRows, error } = await supabase
    .from("clients")
    .select("id,name,document,email,phone,services,properties(id,name,property_type,city,state,characteristics,photo_path)")
    .is("deleted_at", null)
    .order("name");
  const clients = await Promise.all((clientRows ?? []).map(async (client) => ({
    ...client,
    properties: await Promise.all(client.properties.map(async (property) => {
      if (!property.photo_path) return { ...property, photo_url: null };
      const { data: photo, error: photoError } = await supabase.storage
        .from("project-files")
        .createSignedUrl(property.photo_path, 300);
      return { ...property, photo_url: photoError ? null : photo.signedUrl };
    })),
  })));

  return (
    <main className="dashboard-shell min-h-screen">
      <section className="dashboard-card">
        <p className="eyebrow">LV INTELLIGENCE · CADASTROS</p>
        <h1>Clientes finais</h1>
        <RegistryNav canSeeCentral={access.role === "owner" || access.role === "central"} canSeeRonda={access.role === "owner" || access.role === "ronda"} canSeeRh={access.role === "owner" || access.role === "rh"} canInvite={access.role === "owner"} />
        {error ? <p className="feedback error" role="alert">Não foi possível carregar os clientes.</p> : null}
        <CustomerRegistry organizationId={access.organizationId} role={access.role} clients={clients ?? []} />
      </section>
    </main>
  );
}
