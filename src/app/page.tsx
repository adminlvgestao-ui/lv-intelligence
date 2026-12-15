export default function Home() {
  return (
    <main className="flex min-h-screen flex-col items-center justify-center gap-6 px-6 text-center">
      {/* eslint-disable-next-line @next/next/no-img-element */}
      <img src="/logo-lv.svg" alt="LV Intelligence" width={96} height={96} />
      <h1 className="text-3xl font-semibold tracking-tight">LV Intelligence</h1>
      <p className="max-w-md text-lv-muted">
        Plataforma privada em construção. Fase 1 · Etapa 1.1 (fundação do banco de dados e da
        segurança). Login e painel serão entregues na Etapa 1.2.
      </p>
    </main>
  );
}
