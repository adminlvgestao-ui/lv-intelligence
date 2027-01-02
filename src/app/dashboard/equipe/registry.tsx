"use client";

import { FormEvent, useState } from "react";

type Worker = {
  id: string;
  full_name: string;
  email: string;
  phone: string | null;
  employment_type: string;
  job_title: string | null;
  is_active: boolean;
};

const roles = [
  ["central", "Central"],
  ["ronda", "Ronda"],
  ["financeiro", "Financeiro"],
  ["rh", "Recursos Humanos"],
  ["funcionario", "Funcionário"],
];

export default function TeamRegistry({ canInvite, workers }: { canInvite: boolean; workers: Worker[] }) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [message, setMessage] = useState("");

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true);
    setError("");
    setMessage("");
    const form = event.currentTarget;
    const data = new FormData(form);
    const response = await fetch("/api/team/invite", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        email: data.get("email"),
        fullName: data.get("fullName"),
        role: data.get("role"),
        phone: data.get("phone"),
        taxId: data.get("taxId"),
        employmentType: data.get("employmentType"),
        jobTitle: data.get("jobTitle"),
      }),
    });
    const result = await response.json().catch(() => ({}));
    if (!response.ok) setError(result.error || "Não foi possível enviar o convite.");
    else {
      setMessage(result.message || "Convite enviado.");
      form.reset();
    }
    setBusy(false);
  }

  return (
    <>
      {canInvite ? (
        <form className="form-stack registry-form" onSubmit={submit}>
          <h2 className="section-title">Convidar pessoa</h2>
          <p className="muted">O convite cria o acesso privado. A pessoa define a senha e ativa TOTP ao entrar pela primeira vez.</p>
          <label htmlFor="invite-name">Nome completo *</label>
          <input id="invite-name" name="fullName" required maxLength={160} />
          <label htmlFor="invite-email">E-mail *</label>
          <input id="invite-email" name="email" type="email" autoComplete="email" required maxLength={254} />
          <label htmlFor="invite-role">Setor / papel *</label>
          <select id="invite-role" name="role" required defaultValue="funcionario">
            {roles.map(([value, label]) => <option key={value} value={value}>{label}</option>)}
          </select>
          <label htmlFor="employment-type">Vínculo *</label>
          <select id="employment-type" name="employmentType" required defaultValue="clt">
            <option value="clt">CLT</option>
            <option value="cnpj_mei">CNPJ / MEI</option>
          </select>
          <div className="field-grid">
            <div><label htmlFor="worker-phone">Telefone</label><input id="worker-phone" name="phone" type="tel" maxLength={40} /></div>
            <div><label htmlFor="worker-tax-id">CPF / CNPJ</label><input id="worker-tax-id" name="taxId" maxLength={32} /></div>
          </div>
          <label htmlFor="job-title">Cargo / função</label>
          <input id="job-title" name="jobTitle" maxLength={100} />
          <button className="primary-button" type="submit" disabled={busy}>{busy ? "Enviando convite…" : "Enviar convite"}</button>
          {error && <p className="feedback error" role="alert">{error}</p>}
          {message && <p className="feedback success" role="status">{message}</p>}
        </form>
      ) : <p className="muted">Consulta de equipe autorizada ao setor de Recursos Humanos.</p>}

      <section className="registry-list">
        <h2 className="section-title">Pessoas cadastradas</h2>
        {workers.length === 0 ? <p className="muted">Ainda não há pessoas cadastradas.</p> : workers.map((worker) => (
          <article className="registry-item" key={worker.id}>
            <h3>{worker.full_name}</h3>
            <p>{worker.email}{worker.phone ? ` · ${worker.phone}` : ""}</p>
            <p>{worker.employment_type === "clt" ? "CLT" : "CNPJ / MEI"}{worker.job_title ? ` · ${worker.job_title}` : ""}</p>
            <span className="muted">{worker.is_active ? "Ativo" : "Inativo"}</span>
          </article>
        ))}
      </section>
    </>
  );
}
