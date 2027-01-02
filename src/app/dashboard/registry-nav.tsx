import Link from "next/link";

export default function RegistryNav({
  canSeeCentral,
  canSeeRonda,
  canSeeRh,
  canInvite,
}: {
  canSeeCentral: boolean;
  canSeeRonda: boolean;
  canSeeRh: boolean;
  canInvite: boolean;
}) {
  return (
    <nav className="registry-nav" aria-label="Cadastros">
      <Link href="/dashboard">Início</Link>
      {canSeeCentral && <Link href="/dashboard/clientes">Clientes</Link>}
      {canSeeCentral || canSeeRonda ? <Link href="/dashboard/postos">Postos</Link> : null}
      {canSeeRh || canInvite ? <Link href="/dashboard/equipe">Equipe</Link> : null}
    </nav>
  );
}
