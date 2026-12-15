# LV Intelligence

Plataforma **privada** de consultoria, diagnóstico, planejamento e gestão estratégica de segurança patrimonial.

## Status

**Fase 1 · Etapa 1.1 (revisada) — fundação do banco de dados e da segurança.**
Código escrito e revisado; **a validação em PostgreSQL/Supabase real ainda NÃO foi executada** (depende do GitHub Actions).
Veja `docs/TESTES.md` para a matriz completa do que foi executado e do que está pendente.

| Item | Situação |
|---|---|
| Estrutura Next.js + TypeScript + Tailwind | escrita |
| Banco (organização, perfis, auditoria, clientes, empreendimentos, projetos, vistorias, arquivos) — 4 migrações versionadas | escrito, não executado |
| RLS em todas as tabelas, exigindo sessão aal2 | escrito; testes com JWT **simulado** pendentes |
| Fluxo **real** de MFA (TOTP no GoTrue local) | teste escrito, **não executado**; interface de 2FA só na Etapa 1.2 |
| Auditoria imutável e **minimizada (LGPD)** | escrita; limitações em `docs/AUDITORIA_LGPD.md` |
| Backup/restauração com perda completa (public + private, políticas e buckets do Storage, arquivos) em 3 componentes | teste escrito e revisado, **não executado**; `auth`/2FA fora do backup; produção sem backup configurado |
| Provisionamento seguro do administrador | verificações antes do convite testadas com Supabase falso (✅); fluxo real pendente |
| Login, recuperação de senha, painel | **Etapa 1.2 — não iniciada** |

## Estrutura

```
src/                       aplicação Next.js (frontend + servidor)
supabase/config.toml       configuração (cadastro público desabilitado, 2FA habilitado)
supabase/migrations/       migrações versionadas e ADITIVAS (nunca apagam dados)
supabase/tests/database/   testes pgTAP: isolamento, 2FA, auditoria, storage
scripts/                   provisionamento do admin; testes de backup/restauração
tests/unit/                testes (vitest) de variáveis de ambiente e segurança do código
tests/node/                testes (node:test): SQL estático, guardas dos scripts, desenho do backup, provisionamento, TOTP
.github/workflows/ci.yml   executa TODOS os testes automaticamente a cada envio
```

## Princípios de segurança

- Autorização em duas camadas: servidor e RLS no banco. O banco só entrega dados a usuário ativo, `owner` e com sessão **2FA (aal2)**.
- Chaves secretas somente no servidor / GitHub Secrets. Nunca em variáveis `NEXT_PUBLIC_*`.
- Auditoria sem dados pessoais (só colunas autorizadas por tabela); ver `docs/AUDITORIA_LGPD.md`.
- Sem cadastro público. Primeiro administrador por convite (ele define a própria senha; nenhuma senha é criada ou impressa).
- Histórico de auditoria gravado só por gatilhos; ninguém altera ou apaga (nem a `service_role`).
- Preservação de dados: exclusão física bloqueada (usa-se `deleted_at`), chaves estrangeiras `RESTRICT`, migrações sem `DROP`/`DELETE`.

## Limitações conhecidas (honestas)

- O superusuário do PostgreSQL pode, em tese, desativar gatilhos e adulterar o histórico. Mitigação proposta (exportação externa com Object Lock e encadeamento de hashes) **não está implementada** — `docs/AUDITORIA_LGPD.md`.
- O teste de restauração valida o **procedimento** em ambiente local. Backups gerenciados de produção dependem de plano pago e de configuração externa — `docs/BACKUP.md`. Nada foi contratado.
- Testes de banco com JWT simulado **não** comprovam o MFA; o fluxo real tem teste próprio, ainda não executado.
