import { requireDashboardAccess } from "@/lib/access";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import RegistryNav from "../registry-nav";
import PostRegistry from "./registry";

export const dynamic = "force-dynamic";

export default async function PostsPage() {
  const access = await requireDashboardAccess(["owner", "central", "ronda"]);
  const supabase = await createSupabaseServerClient();
  const canCreate = access.role === "owner" || access.role === "central";
  const [{ data: properties, error }, { data: clients }] = await Promise.all([
    supabase
      .from("properties")
      .select("id,name,property_type,city,state,characteristics,photo_path,clients(name)")
      .is("deleted_at", null)
      .order("name"),
    canCreate
      ? supabase.from("clients").select("id,name").is("deleted_at", null).order("name")
      : Promise.resolve({ data: [], error: null }),
  ]);
  const propertiesWithPhotos = await Promise.all((properties ?? []).map(async (property) => {
    if (!property.photo_path) return { ...property, photo_url: null };
    const { data: photo, error: photoError } = await supabase.storage
      .from("project-files")
      .createSignedUrl(property.photo_path, 300);
    return { ...property, photo_url: photoError ? null : photo.signedUrl };
  }));

  return (
    <main className="dashboard-shell min-h-screen">
      <section className="dashboard-card">
        <p className="eyebrow">LV INTELLIGENCE · CADASTROS</p>
        <h1>Empreendimentos e postos</h1>
        <RegistryNav canSeeCentral={access.role === "owner" || access.role === "central"} canSeeRonda={access.role === "owner" || access.role === "ronda"} canSeeRh={false} canInvite={access.role === "owner"} />
        {error ? <p className="feedback error" role="alert">Não foi possível carregar os postos.</p> : null}
        <PostRegistry organizationId={access.organizationId} role={access.role} clients={clients ?? []} properties={propertiesWithPhotos} />
      </section>
    </main>
  );
}
