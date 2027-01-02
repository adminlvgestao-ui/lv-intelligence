import Link from "next/link";

export default function RegistryNav({
  canSeeCentral,
  canSeeRonda,
  canSeeRh,
  canInvite,
  canSeeEmployee = false,
}: {
  canSeeCentral: boolean;
  canSeeRonda: boolean;
  canSeeRh: boolean;
  canInvite: boolean;
  canSeeEmployee?: boolean;
}) {
  return (
    <nav className="registry-nav" aria-label="Cadastros">
      <Link href="/dashboard">Início</Link>
      {canSeeCentral && <Link href="/dashboard/clientes">Clientes</Link>}
      {canSeeCentral || canSeeRonda ? <Link href="/dashboard/postos">Postos</Link> : null}
      {canSeeRh || canInvite ? <Link href="/dashboard/equipe">Equipe</Link> : null}
      {canSeeEmployee && <Link href="/dashboard/funcionario">Meu acesso</Link>}
    </nav>
  );
}
