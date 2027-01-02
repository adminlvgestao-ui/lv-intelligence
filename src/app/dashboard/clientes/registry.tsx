"use client";

import { FormEvent, useState } from "react";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import type { UserRole } from "@/lib/auth-flow";
import { clientServices, type ClientService } from "@/lib/services";

type Customer = {
  id: string;
  name: string;
  document: string | null;
  email: string | null;
  phone: string | null;
  services: ClientService[];
  properties: {
    id: string;
    name: string;
    property_type: string;
    city: string | null;
    state: string | null;
    characteristics: string | null;
    photo_path: string | null;
    photo_url: string | null;
  }[];
};

const propertyTypes = [
  ["condominio", "Condomínio"],
  ["industria", "Indústria"],
  ["empresa", "Empresa"],
  ["comercio", "Comércio"],
  ["residencia", "Residência"],
  ["obra", "Obra"],
];

export default function CustomerRegistry({
  organizationId,
  role,
  clients,
}: {
  organizationId: string;
  role: UserRole;
  clients: Customer[];
}) {
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  const [error, setError] = useState("");
  const [serviceFilter, setServiceFilter] = useState("");
  const canEdit = role === "owner" || role === "central";
  const visibleClients = serviceFilter
    ? clients.filter((client) => client.services.includes(serviceFilter as ClientService))
    : clients;

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = event.currentTarget;
    const data = new FormData(form);
    const services = data.getAll("services").map(String);
    if (services.length === 0) {
      setError("Selecione ao menos um serviço.");
      return;
    }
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
    const { data: created, error: createError } = await supabase.rpc("create_customer_with_services", {
      p_organization_id: organizationId,
      p_client_name: String(data.get("clientName")).trim(),
      p_document: String(data.get("document") || "").trim() || null,
      p_contact_name: String(data.get("contactName") || "").trim() || null,
      p_email: String(data.get("email") || "").trim() || null,
      p_phone: String(data.get("phone") || "").trim() || null,
      p_property_name: String(data.get("propertyName")).trim(),
      p_property_type: String(data.get("propertyType")),
      p_city: String(data.get("city") || "").trim() || null,
      p_state: String(data.get("state") || "").trim().toUpperCase() || null,
      p_characteristics: String(data.get("characteristics") || "").trim() || null,
      p_services: services,
    });
    if (createError || !created) {
      setError("Não foi possível salvar o cliente e o imóvel. Confira os dados e tente novamente.");
      setBusy(false);
      return;
    }

    if (file instanceof File && file.size > 0) {
      const extension = file.type === "image/png" ? "png" : file.type === "image/webp" ? "webp" : "jpg";
      const path = `${organizationId}/clients/${crypto.randomUUID()}.${extension}`;
      const { error: uploadError } = await supabase.storage.from("project-files").upload(path, file, {
        contentType: file.type,
        upsert: false,
      });
      if (uploadError) {
        setMessage("Cliente e imóvel salvos. A foto não foi enviada; você pode tentar novamente mais tarde.");
      } else {
        const { error: updateError } = await supabase
          .from("properties")
          .update({ photo_path: path })
          .eq("id", created.property_id);
        setMessage(updateError
          ? "Cliente e imóvel salvos, mas a foto não pôde ser vinculada."
          : "Cliente, imóvel e foto cadastrados.");
      }
    } else {
      setMessage("Cliente e imóvel cadastrados.");
    }
    form.reset();
    setBusy(false);
  }

  async function saveServices(clientId: string, form: HTMLFormElement) {
    const selected = new FormData(form).getAll("services").map(String) as ClientService[];
    if (selected.length === 0) {
      setError("O cliente precisa ter ao menos um serviço.");
      return;
    }
    setBusy(true);
    setError("");
    setMessage("");
    const { error: updateError } = await createSupabaseBrowserClient()
      .from("clients")
      .update({ services: selected })
      .eq("id", clientId);
    if (updateError) setError("Não foi possível atualizar os serviços do cliente.");
    else setMessage("Serviços do cliente atualizados.");
    setBusy(false);
  }

  return (
    <>
      {canEdit && <form className="form-stack registry-form" onSubmit={submit}>
        <h2 className="section-title">Novo cliente e imóvel</h2>
        <label htmlFor="client-name">Nome do cliente *</label>
        <input id="client-name" name="clientName" required maxLength={160} />
        <label htmlFor="document">Documento</label>
        <input id="document" name="document" autoComplete="off" maxLength={32} />
        <div className="field-grid">
          <div><label htmlFor="contact-name">Contato</label><input id="contact-name" name="contactName" maxLength={120} /></div>
          <div><label htmlFor="client-email">E-mail</label><input id="client-email" name="email" type="email" maxLength={254} /></div>
        </div>
        <label htmlFor="client-phone">Telefone</label>
        <input id="client-phone" name="phone" type="tel" autoComplete="tel" maxLength={40} />
        <fieldset className="service-options">
          <legend>Serviços contratados *</legend>
          {clientServices.map(({ value, label }) => (
            <label key={value}>
              <input name="services" type="checkbox" value={value} />
              {label}
            </label>
          ))}
        </fieldset>
        <label htmlFor="property-name">Nome do imóvel *</label>
        <input id="property-name" name="propertyName" required maxLength={160} />
        <label htmlFor="property-type">Tipo de imóvel *</label>
        <select id="property-type" name="propertyType" required defaultValue="empresa">
          {propertyTypes.map(([value, label]) => <option key={value} value={value}>{label}</option>)}
        </select>
        <div className="field-grid">
          <div><label htmlFor="city">Cidade</label><input id="city" name="city" maxLength={100} /></div>
          <div><label htmlFor="state">UF</label><input id="state" name="state" maxLength={2} /></div>
        </div>
        <label htmlFor="characteristics">Características do imóvel</label>
        <textarea id="characteristics" name="characteristics" rows={3} maxLength={2000} />
        <label htmlFor="photo">Foto do imóvel (JPG, PNG ou WEBP; até 5 MB)</label>
        <input id="photo" name="photo" type="file" accept="image/jpeg,image/png,image/webp" />
        <button className="primary-button" type="submit" disabled={busy}>{busy ? "Salvando…" : "Cadastrar cliente"}</button>
        {error && <p className="feedback error" role="alert">{error}</p>}
        {message && <p className="feedback success" role="status">{message}</p>}
      </form>}

      <section className="registry-list">
        <div className="filter-row">
          <h2 className="section-title">Clientes cadastrados</h2>
          <label htmlFor="service-filter">Filtrar por serviço</label>
          <select id="service-filter" value={serviceFilter} onChange={(event) => setServiceFilter(event.target.value)}>
            <option value="">Todos os serviços permitidos</option>
            {clientServices.map(({ value, label }) => <option key={value} value={value}>{label}</option>)}
          </select>
        </div>
        {visibleClients.length === 0 ? <p className="muted">Nenhum cliente encontrado para este filtro.</p> : visibleClients.map((client) => (
          <article className="registry-item" key={client.id}>
            <h3>{client.name}</h3>
            <p>Serviços: {client.services.map((value) => clientServices.find((service) => service.value === value)?.label ?? value).join(", ")}</p>
            {client.email && <p>{client.email}</p>}
            {client.phone && <p>{client.phone}</p>}
            {client.properties.map((property) => (
              <div className="registry-subitem" key={property.id}>
                <strong>{property.name}</strong>
                <span>{property.city}{property.state ? ` · ${property.state}` : ""}</span>
                {property.characteristics && <p>{property.characteristics}</p>}
                {property.photo_url && (
                  // eslint-disable-next-line @next/next/no-img-element
                  <img className="registry-photo" src={property.photo_url} alt={`Imóvel ${property.name}`} loading="lazy" />
                )}
                {property.photo_path && !property.photo_url && <span className="muted">Foto privada indisponível.</span>}
              </div>
            ))}
            {canEdit && <form className="service-edit" onSubmit={(event) => { event.preventDefault(); void saveServices(client.id, event.currentTarget); }}>
              <strong>Editar serviços</strong>
              <div className="service-options compact">
                {clientServices.map(({ value, label }) => (
                  <label key={value}>
                    <input name="services" type="checkbox" value={value} defaultChecked={client.services.includes(value)} />
                    {label}
                  </label>
                ))}
              </div>
              <button className="secondary-button" type="submit" disabled={busy}>Salvar serviços</button>
            </form>}
          </article>
        ))}
      </section>
    </>
  );
}
