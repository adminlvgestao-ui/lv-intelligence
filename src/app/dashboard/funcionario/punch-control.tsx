"use client";

import { FormEvent, useState } from "react";
import { useRouter } from "next/navigation";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

export default function PunchControl({
  organizationId,
  workerId,
  hasOpenShift,
}: {
  organizationId: string;
  workerId: string;
  hasOpenShift: boolean;
}) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [message, setMessage] = useState("");

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = event.currentTarget;
    const file = new FormData(form).get("selfie");
    if (!(file instanceof File) || file.size === 0) {
      setError("Tire uma selfie para registrar o ponto.");
      return;
    }
    if (!["image/jpeg", "image/png", "image/webp"].includes(file.type) || file.size > 8 * 1024 * 1024) {
      setError("Use uma foto JPG, PNG ou WEBP de até 8 MB.");
      return;
    }

    setBusy(true);
    setError("");
    setMessage("");
    const location = await new Promise<{ latitude: number; longitude: number } | null>((resolve) => {
      if (!navigator.geolocation) return resolve(null);
      navigator.geolocation.getCurrentPosition(
        ({ coords }) => resolve({ latitude: coords.latitude, longitude: coords.longitude }),
        () => resolve(null),
        { enableHighAccuracy: false, timeout: 5000, maximumAge: 30000 },
      );
    });

    const extension = file.type === "image/png" ? "png" : file.type === "image/webp" ? "webp" : "jpg";
    const path = `${organizationId}/attendance/${workerId}/${crypto.randomUUID()}.${extension}`;
    const supabase = createSupabaseBrowserClient();
    const { error: uploadError } = await supabase.storage.from("attendance-proof").upload(path, file, {
      contentType: file.type,
      upsert: false,
    });
    if (uploadError) {
      setError("Não foi possível guardar a foto de comprovação.");
      setBusy(false);
      return;
    }

    const { error: punchError } = await supabase.rpc("punch_worker", {
      p_photo_path: path,
      p_latitude: location?.latitude ?? null,
      p_longitude: location?.longitude ?? null,
    });
    if (punchError) {
      setError("Não foi possível registrar o ponto. A foto enviada não foi vinculada ao registro.");
      setBusy(false);
      return;
    }
    setMessage(location ? "Ponto registrado com foto e localização." : "Ponto registrado com foto. Localização não disponível.");
    form.reset();
    setBusy(false);
    router.refresh();
  }

  return (
    <form className="form-stack registry-form" onSubmit={submit}>
      <h2 className="section-title">Bater ponto</h2>
      <p className="muted">{hasOpenShift ? "Registre a saída." : "Registre a entrada."} A selfie é obrigatória; a localização é opcional e depende da permissão do navegador.</p>
      <label htmlFor="selfie">Selfie de comprovação (JPG, PNG ou WEBP; até 8 MB) *</label>
      <input id="selfie" name="selfie" type="file" accept="image/jpeg,image/png,image/webp" capture="user" required />
      <button className="primary-button" type="submit" disabled={busy}>
        {busy ? "Registrando…" : hasOpenShift ? "Registrar saída" : "Registrar entrada"}
      </button>
      {error && <p className="feedback error" role="alert">{error}</p>}
      {message && <p className="feedback success" role="status">{message}</p>}
    </form>
  );
}
