"use client";

import { FormEvent, useState } from "react";
import { useRouter } from "next/navigation";
import type { UserRole } from "@/lib/auth-flow";
import { clientServices } from "@/lib/services";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

type ClientOption = { id: string; name: string; services: string[] };
type WorkerOption = { id: string; full_name: string };
type Property = {
  id: string;
  client_id: string;
  name: string;
  property_type: string;
  city: string | null;
  state: string | null;
  characteristics: string | null;
  photo_path: string | null;
  photo_url: string | null;
  clients: { name: string; services: string[] } | { name: string; services: string[] }[] | null;
};
type Assignment = { property_id: string; worker_id: string; is_active: boolean };
type Extra = {
  id: string;
  client_id: string;
  property_id: string;
  service_date: string;
  start_time: string;
  end_time: string;
  status: string;
  client_name: string;
  property_name: string;
  workers: string[];
};
type Occurrence = {
  id: string;
  property_id: string;
  title: string;
  details: string;
  occurred_at: string;
  property_name: string;
};

const types = [
  ["condominio", "Condomínio"],
  ["industria", "Indústria"],
  ["empresa", "Empresa"],
  ["comercio", "Comércio"],
  ["residencia", "Residência"],
  ["obra", "Obra"],
];

export default function PostRegistry({
  organizationId,
  userId,
  role,
  clients,
  properties,
  workers,
  assignments,
  extras,
  occurrences,
}: {
  organizationId: string;
  userId: string;
  role: UserRole;
  clients: ClientOption[];
  properties: Property[];
  workers: WorkerOption[];
  assignments: Assignment[];
  extras: Extra[];
  occurrences: Occurrence[];
}) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const [error, setError] = useState("");
  const [extraClientId, setExtraClientId] = useState("");
  const [postFilter, setPostFilter] = useState("");
  const [selectedPropertyWorkers, setSelectedPropertyWorkers] = useState<Record<string, string[]>>({});
  const canCreate = role === "owner" || role === "central";
  const canManageTeam = role === "owner";
  const visibleProperties = postFilter
    ? properties.filter((property) => {
      const client = Array.isArray(property.clients) ? property.clients[0] : property.clients;
      return client?.services.includes(postFilter);
    })
    : properties;

  function validatePhoto(file: FormDataEntryValue | null) {
    if (!(file instanceof File) || file.size === 0) return null;
    if (file.size > 5 * 1024 * 1024) return "A foto deve ter até 5 MB.";
    if (!["image/jpeg", "image/png", "image/webp"].includes(file.type)) return "Use uma foto JPG, PNG ou WEBP.";
    return null;
  }

  async function submitProperty(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = event.currentTarget;
    const data = new FormData(form);
    const photo = data.get("photo");
    const photoError = validatePhoto(photo);
    if (photoError) {
      setError(photoError);
      return;
    }

    setBusy(true);
    setError("");
    setMessage("");
    const supabase = createSupabaseBrowserClient();
    const { data: property, error: insertError } = await supabase
      .from("properties")
      .insert({
        organization_id: organizationId,
        client_id: String(data.get("clientId")),
        name: String(data.get("name")).trim(),
        property_type: String(data.get("propertyType")),
        city: String(data.get("city") || "").trim() || null,
        state: String(data.get("state") || "").trim().toUpperCase() || null,
        characteristics: String(data.get("characteristics") || "").trim() || null,
      })
      .select("id")
      .single();
    if (insertError || !property) {
      setError("Não foi possível cadastrar o posto. Confira os dados e o setor de acesso.");
      setBusy(false);
      return;
    }

    if (photo instanceof File && photo.size > 0) {
      const extension = photo.type === "image/png" ? "png" : photo.type === "image/webp" ? "webp" : "jpg";
      const path = `${organizationId}/properties/${property.id}/${crypto.randomUUID()}.${extension}`;
      const { error: uploadError } = await supabase.storage.from("project-files").upload(path, photo, {
        contentType: photo.type,
        upsert: false,
      });
      if (uploadError) {
        setMessage("Posto cadastrado. A foto não foi enviada; você pode tentar novamente mais tarde.");
      } else {
        const { error: updateError } = await supabase.from("properties").update({ photo_path: path }).eq("id", property.id);
        setMessage(updateError ? "Posto cadastrado, mas a foto não pôde ser vinculada." : "Posto e foto cadastrados.");
      }
    } else {
      setMessage("Posto cadastrado.");
    }
    form.reset();
    setBusy(false);
    router.refresh();
  }

  async function saveAssignments(propertyId: string, selectedIds: string[]) {
    setBusy(true);
    setError("");
    setMessage("");
    const supabase = createSupabaseBrowserClient();
    const current = assignments.filter((assignment) => assignment.property_id === propertyId);
    for (const assignment of current) {
      const shouldBeActive = selectedIds.includes(assignment.worker_id);
      if (assignment.is_active !== shouldBeActive) {
        const { error: updateError } = await supabase
          .from("property_workers")
          .update({ is_active: shouldBeActive })
          .eq("property_id", propertyId)
          .eq("worker_id", assignment.worker_id);
        if (updateError) {
          setError("Não foi possível atualizar a equipe do posto.");
          setBusy(false);
          return;
        }
      }
    }
    for (const workerId of selectedIds) {
      if (!current.some((assignment) => assignment.worker_id === workerId)) {
        const { error: insertError } = await supabase.from("property_workers").insert({
          organization_id: organizationId,
          property_id: propertyId,
          worker_id: workerId,
        });
        if (insertError) {
          setError("Não foi possível vincular toda a equipe selecionada.");
          setBusy(false);
          return;
        }
      }
    }
    setMessage("Equipe do posto atualizada.");
    setBusy(false);
    router.refresh();
  }

  async function scheduleExtra(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = event.currentTarget;
    const data = new FormData(form);
    const workerIds = data.getAll("workerIds").map(String);
    if (workerIds.length === 0) {
      setError("Selecione ao menos um vigilante.");
      return;
    }
    setBusy(true);
    setError("");
    setMessage("");
    const { error: scheduleError } = await createSupabaseBrowserClient().rpc("schedule_service_extra", {
      p_client_id: String(data.get("clientId")),
      p_property_id: String(data.get("propertyId")),
      p_service_date: String(data.get("serviceDate")),
      p_start_time: String(data.get("startTime")),
      p_end_time: String(data.get("endTime")),
      p_notes: String(data.get("notes") || "").trim() || null,
      p_worker_ids: workerIds,
    });
    if (scheduleError) setError("Não foi possível agendar o extra. Confira cliente, posto, horários e equipe.");
    else {
      setMessage("Extra agendado. A equipe escalada receberá uma notificação interna.");
      form.reset();
      setExtraClientId("");
      router.refresh();
    }
    setBusy(false);
  }

  async function submitOccurrence(propertyId: string, form: HTMLFormElement) {
    const data = new FormData(form);
    setBusy(true);
    setError("");
    setMessage("");
    const { error: occurrenceError } = await createSupabaseBrowserClient()
      .from("post_occurrences")
      .insert({
        organization_id: organizationId,
        property_id: propertyId,
        created_by: userId,
        title: String(data.get("title")).trim(),
        details: String(data.get("details")).trim(),
      });
    if (occurrenceError) setError("Não foi possível registrar o alerta do posto.");
    else {
      setMessage("Alerta registrado.");
      form.reset();
      router.refresh();
    }
    setBusy(false);
  }

  return (
    <>
      {canCreate && <form className="form-stack registry-form" onSubmit={submitProperty}>
        <h2 className="section-title">Cadastrar novo posto</h2>
        {clients.length === 0 ? <p className="muted">Cadastre primeiro um cliente para vincular o posto.</p> : <>
          <label htmlFor="client-id">Cliente *</label>
          <select id="client-id" name="clientId" required defaultValue="">
            <option value="" disabled>Selecione</option>
            {clients.map((client) => <option key={client.id} value={client.id}>{client.name}</option>)}
          </select>
          <label htmlFor="post-name">Empreendimento / posto *</label>
          <input id="post-name" name="name" required maxLength={160} />
          <label htmlFor="post-type">Tipo *</label>
          <select id="post-type" name="propertyType" required defaultValue="empresa">
            {types.map(([value, label]) => <option key={value} value={value}>{label}</option>)}
          </select>
          <div className="field-grid">
            <div><label htmlFor="post-city">Cidade</label><input id="post-city" name="city" maxLength={100} /></div>
            <div><label htmlFor="post-state">UF</label><input id="post-state" name="state" maxLength={2} /></div>
          </div>
          <label htmlFor="post-characteristics">Características e observações do local</label>
          <textarea id="post-characteristics" name="characteristics" rows={3} maxLength={2000} />
          <label htmlFor="post-photo">Foto do local (JPG, PNG ou WEBP; até 5 MB)</label>
          <input id="post-photo" name="photo" type="file" accept="image/jpeg,image/png,image/webp" />
          <p className="muted">A integração de câmeras e análise por IA fica preparada no cadastro, mas não é ativada nesta etapa.</p>
          <button className="primary-button" type="submit" disabled={busy}>{busy ? "Salvando…" : "Cadastrar posto"}</button>
        </>}
      </form>}

      {canManageTeam && workers.length > 0 && <form className="form-stack registry-form" onSubmit={scheduleExtra}>
        <h2 className="section-title">Agendar evento / extra</h2>
        <label htmlFor="extra-client">Cliente com serviço evento/extra *</label>
        <select id="extra-client" name="clientId" required value={extraClientId} onChange={(event) => setExtraClientId(event.target.value)}>
          <option value="">Selecione</option>
          {clients.filter((client) => client.services.includes("evento_extra")).map((client) => (
            <option key={client.id} value={client.id}>{client.name}</option>
          ))}
        </select>
        <label htmlFor="extra-property">Local / posto *</label>
        <select id="extra-property" name="propertyId" required defaultValue="">
          <option value="">Selecione</option>
          {properties.filter((property) => property.client_id === extraClientId).map((property) => (
            <option key={property.id} value={property.id}>{property.name}</option>
          ))}
        </select>
        <label htmlFor="extra-date">Data *</label>
        <input id="extra-date" name="serviceDate" type="date" required />
        <div className="field-grid">
          <div><label htmlFor="extra-start">Início *</label><input id="extra-start" name="startTime" type="time" required /></div>
          <div><label htmlFor="extra-end">Fim *</label><input id="extra-end" name="endTime" type="time" required /></div>
        </div>
        <fieldset className="service-options">
          <legend>Vigilantes escalados *</legend>
          {workers.map((worker) => (
            <label key={worker.id}><input name="workerIds" type="checkbox" value={worker.id} />{worker.full_name}</label>
          ))}
        </fieldset>
        <label htmlFor="extra-notes">Observações</label>
        <textarea id="extra-notes" name="notes" rows={2} maxLength={1000} />
        <button className="primary-button" type="submit" disabled={busy}>{busy ? "Agendando…" : "Agendar extra"}</button>
      </form>}

      <section className="registry-list">
        <h2 className="section-title">Próximos eventos / extras</h2>
        {extras.length === 0 ? <p className="muted">Não há extras futuros para este acesso.</p> : extras.map((extra) => (
          <article className="registry-item" key={extra.id}>
            <h3>{extra.client_name} · {extra.property_name}</h3>
            <p>{extra.service_date} · {extra.start_time.slice(0, 5)}–{extra.end_time.slice(0, 5)}</p>
            {extra.workers.length > 0 && <p>Equipe: {extra.workers.join(", ")}</p>}
            {role === "funcionario" && <span className="feedback success" role="status">Notificação interna: você está escalado.</span>}
          </article>
        ))}
      </section>

      <section className="registry-list">
        <div className="filter-row">
          <h2 className="section-title">Postos cadastrados</h2>
          <label htmlFor="post-filter">Filtrar por serviço</label>
          <select id="post-filter" value={postFilter} onChange={(event) => setPostFilter(event.target.value)}>
            <option value="">Todos os serviços permitidos</option>
            {clientServices.map(({ value, label }) => <option key={value} value={value}>{label}</option>)}
          </select>
        </div>
        {visibleProperties.length === 0 ? <p className="muted">Não há postos disponíveis para este acesso.</p> : visibleProperties.map((property) => {
          const client = Array.isArray(property.clients) ? property.clients[0] : property.clients;
          const activeAssignmentIds = assignments
            .filter((assignment) => assignment.property_id === property.id && assignment.is_active)
            .map((assignment) => assignment.worker_id);
          const selectedIds = selectedPropertyWorkers[property.id] ?? activeAssignmentIds;
          return (
            <article className="registry-item" key={property.id}>
              <h3>{property.name}</h3>
              <p>{client?.name || "Cliente"} · {property.city}{property.state ? ` / ${property.state}` : ""}</p>
              {client && <p>Serviços: {client.services.map((value) => clientServices.find((service) => service.value === value)?.label ?? value).join(", ")}</p>}
              {property.characteristics && <p>{property.characteristics}</p>}
              {property.photo_url && (
                // eslint-disable-next-line @next/next/no-img-element
                <img className="registry-photo" src={property.photo_url} alt={`Posto ${property.name}`} loading="lazy" />
              )}
              {property.photo_path && !property.photo_url && <span className="muted">Foto privada indisponível.</span>}
              {canManageTeam && <fieldset className="service-options compact">
                <legend>Equipe vinculada</legend>
                {workers.map((worker) => (
                  <label key={worker.id}>
                    <input
                      type="checkbox"
                      checked={selectedIds.includes(worker.id)}
                      onChange={(event) => setSelectedPropertyWorkers((current) => {
                        const selected = current[property.id] ?? activeAssignmentIds;
                        return { ...current, [property.id]: event.target.checked
                          ? [...selected, worker.id]
                          : selected.filter((id) => id !== worker.id) };
                      })}
                    />
                    {worker.full_name}
                  </label>
                ))}
                <button className="secondary-button" type="button" disabled={busy} onClick={() => void saveAssignments(property.id, selectedIds)}>
                  Salvar equipe do posto
                </button>
              </fieldset>}
              {role === "funcionario" && <form className="occurrence-form" onSubmit={(event) => {
                event.preventDefault();
                void submitOccurrence(property.id, event.currentTarget);
              }}>
                <label htmlFor={`occurrence-title-${property.id}`}>Novo alerta / ocorrência</label>
                <input id={`occurrence-title-${property.id}`} name="title" required maxLength={160} placeholder="Título" />
                <textarea name="details" required maxLength={2000} rows={2} placeholder="Descreva o ocorrido" />
                <button className="secondary-button" type="submit" disabled={busy}>Registrar alerta</button>
              </form>}
              {occurrences.filter((occurrence) => occurrence.property_id === property.id).map((occurrence) => (
                <div className="registry-subitem" key={occurrence.id}>
                  <strong>{occurrence.title}</strong>
                  <p>{new Date(occurrence.occurred_at).toLocaleString("pt-BR")}</p>
                  <p>{occurrence.details}</p>
                </div>
              ))}
            </article>
          );
        })}
      </section>
      {error && <p className="feedback error" role="alert">{error}</p>}
      {message && <p className="feedback success" role="status">{message}</p>}
    </>
  );
}
