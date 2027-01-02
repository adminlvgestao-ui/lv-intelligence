import { requireDashboardAccess } from "@/lib/access";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import RegistryNav from "../registry-nav";
import TeamRegistry from "./registry";

export const dynamic = "force-dynamic";

export default async function TeamPage() {
  const access = await requireDashboardAccess(["owner", "rh"]);
  const supabase = await createSupabaseServerClient();
  const [{ data: workers, error }, { data: entries, error: attendanceError }] = await Promise.all([
    supabase
      .from("workers")
      .select("id,full_name,email,phone,employment_type,job_title,is_active")
      .is("deleted_at", null)
      .order("full_name"),
    supabase
      .from("attendance_entries")
      .select("id,worker_id,clock_in_at,clock_out_at,clock_in_photo_path,clock_out_photo_path,clock_in_latitude,clock_in_longitude,clock_out_latitude,clock_out_longitude")
      .order("clock_in_at", { ascending: false })
      .limit(100),
  ]);
  const attendance = await Promise.all((entries ?? []).map(async (entry) => {
    const [clockIn, clockOut] = await Promise.all([
      supabase.storage.from("attendance-proof").createSignedUrl(entry.clock_in_photo_path, 300),
      entry.clock_out_photo_path
        ? supabase.storage.from("attendance-proof").createSignedUrl(entry.clock_out_photo_path, 300)
        : Promise.resolve({ data: null, error: null }),
    ]);
    return {
      ...entry,
      worker_name: workers?.find((worker) => worker.id === entry.worker_id)?.full_name ?? "Funcionário",
      clock_in_photo_url: clockIn.error ? null : clockIn.data.signedUrl,
      clock_out_photo_url: clockOut.error ? null : clockOut.data?.signedUrl ?? null,
    };
  }));

  return (
    <main className="dashboard-shell min-h-screen">
      <section className="dashboard-card">
        <p className="eyebrow">LV INTELLIGENCE · CADASTROS</p>
        <h1>Equipe e prestadores</h1>
        <RegistryNav canSeeCentral={false} canSeeRonda={false} canSeeRh canInvite={access.role === "owner"} />
        {error || attendanceError ? <p className="feedback error" role="alert">Não foi possível carregar a equipe ou o ponto.</p> : null}
        <TeamRegistry canInvite={access.role === "owner"} workers={workers ?? []} attendance={attendance} />
      </section>
    </main>
  );
}
