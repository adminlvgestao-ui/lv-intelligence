"use client";

import { FormEvent, useState } from "react";
import type { UserRole } from "@/lib/auth-flow";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

type ClientOption = { id: string; name: string };
type Property = {
  id: string;
  name: string;
  property_type: string;
  city: string | null;
  state: string | null;
  characteristics: string | null;
  photo_path: string | null;
  photo_url: string | null;
  clients: { name: string } | { name: string }[] | null;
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
  role,
  clients,
  properties,
}: {
  organizationId: string;
  role: UserRole;
  clients: ClientOption[];
  properties: Property[];
}) {
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const [error, setError] = useState("");
  const canCreate = role === "owner" || role === "central";

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = event.currentTarget;
    const data = new FormData(form);
    const file = data.get("photo");
    if (file instanceof File && file.size > 5 * 1024 * 1024) {
      setError("A foto deve ter até 5 MB.");
      return;
    }
    if (file instanceof File && file.size > 0 && !["image/jpeg", "image/png", "image/webp"].includes(file.type)) {
      setError("Use uma foto JPG, PNG ou WEBP.");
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

    if (file instanceof File && file.size > 0) {
      const extension = file.type === "image/png" ? "png" : file.type === "image/webp" ? "webp" : "jpg";
      const path = `${organizationId}/properties/${crypto.randomUUID()}.${extension}`;
      const { error: uploadError } = await supabase.storage.from("project-files").upload(path, file, {
        contentType: file.type,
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
  }

  return (
    <>
      {canCreate ? (
        <form className="form-stack registry-form" onSubmit={submit}>
          <h2 className="section-title">Novo posto de serviço</h2>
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
            <button className="primary-button" type="submit" disabled={busy}>{busy ? "Salvando…" : "Cadastrar posto"}</button>
          </>}
          {error && <p className="feedback error" role="alert">{error}</p>}
          {message && <p className="feedback success" role="status">{message}</p>}
        </form>
      ) : <p className="muted">Consulta de postos do setor Ronda.</p>}

      <section className="registry-list">
        <h2 className="section-title">Postos cadastrados</h2>
        {properties.length === 0 ? <p className="muted">Ainda não há postos cadastrados.</p> : properties.map((property) => {
          const client = Array.isArray(property.clients) ? property.clients[0] : property.clients;
          return (
            <article className="registry-item" key={property.id}>
              <h3>{property.name}</h3>
              <p>{client?.name || "Cliente"} · {property.city}{property.state ? ` / ${property.state}` : ""}</p>
              {property.characteristics && <p>{property.characteristics}</p>}
              {property.photo_url && (
                // eslint-disable-next-line @next/next/no-img-element
                <img className="registry-photo" src={property.photo_url} alt={`Posto ${property.name}`} loading="lazy" />
              )}
              {property.photo_path && !property.photo_url && <span className="muted">Foto privada indisponível.</span>}
            </article>
          );
        })}
      </section>
    </>
  );
}
