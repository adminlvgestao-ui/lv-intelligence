# LV Intelligence

Plataforma **privada** de consultoria, diagnóstico, planejamento e gestão estratégica de segurança patrimonial.

## Status

**Etapas 3.1 e 4 mescladas.** Produção está publicada em `https://lv-intelligence.vercel.app/`, com o projeto Supabase hospedado. As migrations 0001–0006 foram aplicadas em produção; a 0005 foi aplicada pelo SQL Editor para corrigir privilégios da `service_role`. O administrador inicial foi provisionado, configurou TOTP e acessou o dashboard. A Etapa 5 está em desenvolvimento nesta branch e a migration 0007 ainda não foi aplicada em produção.

No Supabase, mantenha a **Site URL** como `https://lv-intelligence.vercel.app` e inclua `https://lv-intelligence.vercel.app/auth/callback**` em **Authentication → URL Configuration → Redirect URLs**, para permitir o callback com `?next=/reset-password`.
Veja `docs/TESTES.md` para a matriz de testes do banco e o que permanece pendente.

| Item | Situação |
|---|---|
| Estrutura Next.js + TypeScript + Tailwind | escrita |
| Banco (organização, perfis, auditoria, clientes, empreendimentos, projetos, vistorias, arquivos) — migrations numeradas desde 0001 | 0001–0006 aplicadas em produção; 0007 (organização operacional) nesta branch |
| RLS em todas as tabelas, exigindo sessão aal2 | testes pgTAP de isolamento por papel/empresa, posto, eventos, ponto, auditoria e Storage; validação completa aguardando CI desta branch |
| Fluxo **real** de MFA (TOTP no GoTrue local) | login por senha, restrições aal1, TOTP incorreto recusado e correto aceito; JWT aal2 e isolamento verificados (CI ✅) |
| Auditoria imutável e **minimizada (LGPD)** | testes pgTAP passaram; limitações em `docs/AUDITORIA_LGPD.md` |
| Backup/restauração com perda completa (public + private, políticas e buckets do Storage, arquivos) em 3 componentes | teste preservado para workflow manual, **não executado**; `auth`/2FA fora do backup; produção sem backup configurado |
| Provisionamento seguro do administrador | fluxo real passou: provisionamento idempotente, cadastro público recusado e segundo administrador recusado sem convite órfão (CI ✅) |
| Login, recuperação de senha, 2FA e página inicial protegida | publicado; administrador inicial provisionado e TOTP ativo |
| Correção do primeiro acesso (Etapa 3.1) | mesclada: convite com fragmento de sessão, QR TOTP, rate limit de recuperação, visibilidade de senha e grants da `service_role` |
| Estrutura empresarial (Etapa 4) | mesclada: papéis por setor, cadastros-base, convites da equipe e dashboard do dono |
| Organização operacional (Etapa 5) | nesta branch: serviços de clientes, equipe por posto, eventos/extras, notificações internas e ponto por selfie |

Para habilitar convites da equipe no deploy, configure `SUPABASE_SERVICE_ROLE_KEY` como variável **server-only** no Vercel. Nunca use prefixo `NEXT_PUBLIC_`, não a coloque no repositório e não a exponha em logs. A migration 0006 mantém RLS e exige `aal2` em todos os módulos.

### Acesso por setor (Etapa 4)

| Papel | Acesso nesta etapa |
|---|---|
| Dono | Visão geral e todos os cadastros da própria empresa; pode convidar pessoas e atribuir setor |
| Central | Clientes, imóveis/postos e suas fotos |
| Ronda | Consulta aos cadastros-base de postos e fotos vinculadas; operação de ronda fica para etapa futura |
| Financeiro | Sem dados financeiros/operacionais nesta etapa |
| RH | Cadastros-base de funcionários e prestadores |
| Funcionário | Somente o próprio cadastro de equipe |

Todo acesso continua exigindo sessão `aal2` e filtragem por `organization_id`. Novos usuários entram por convite do dono, definem sua senha e configuram TOTP no primeiro acesso; não há cadastro público.

### Organização operacional (Etapa 5)

Os serviços do cliente são ronda, monitoramento, escolta, posto fixo, evento/extra e projeto de segurança. Dono e Central veem os clientes da própria empresa; Ronda vê somente clientes com serviço de ronda; Funcionário vê somente os clientes dos postos ativos atribuídos. Financeiro e RH não veem os clientes. Essas regras também são aplicadas no PostgreSQL por RLS, não apenas nas telas.

O Dono vincula funcionários aos postos e agenda extras com local, data, horário e equipe. A escala cria uma notificação interna no acesso do funcionário. Funcionários veem somente seus postos e respectivos clientes/alertas. O ponto guarda horário gerado pelo banco e uma selfie obrigatória em bucket privado; localização é opcional e depende de permissão do navegador. Dono e RH consultam registros e comprovantes. Não há reconhecimento facial, integração de câmeras/IA, WhatsApp ou notificações push nesta etapa.

## Estrutura

```
src/                       aplicação Next.js (frontend + servidor)
supabase/config.toml       configuração (cadastro público desabilitado, 2FA habilitado)
supabase/migrations/       migrações versionadas e ADITIVAS (nunca apagam dados)
supabase/tests/database/   testes pgTAP: isolamento, 2FA, auditoria, storage
scripts/                   provisionamento do admin; testes de backup/restauração
tests/unit/                testes (vitest) de variáveis de ambiente e segurança do código
tests/node/                testes (node:test): SQL estático, guardas dos scripts, desenho do backup, provisionamento, TOTP
.github/workflows/ci.yml   executa os testes não destrutivos automaticamente a cada envio
.github/workflows/backup-restore-manual.yml   teste destrutivo de backup/restauração, somente manual
```

## Princípios de segurança

- Autorização em duas camadas: servidor e RLS no banco. O banco só entrega os módulos autorizados a usuário ativo, com sessão **2FA (aal2)** e isolada pela organização.
- Chaves secretas somente no servidor / GitHub Secrets. Nunca em variáveis `NEXT_PUBLIC_*`.
- Auditoria sem dados pessoais (só colunas autorizadas por tabela); ver `docs/AUDITORIA_LGPD.md`.
- Sem cadastro público. Primeiro administrador por convite (ele define a própria senha; nenhuma senha é criada ou impressa).
- Convites de equipe são enviados pelo servidor; `SUPABASE_SERVICE_ROLE_KEY` só pode existir como variável server-only no Vercel. O cliente nunca recebe essa chave.
- Histórico de auditoria gravado só por gatilhos; ninguém altera ou apaga (nem a `service_role`).
- Preservação de dados: exclusão física bloqueada (usa-se `deleted_at`), chaves estrangeiras `RESTRICT`, migrações sem `DROP`/`DELETE`.

## Limitações conhecidas (honestas)

- O superusuário do PostgreSQL pode, em tese, desativar gatilhos e adulterar o histórico. Mitigação proposta (exportação externa com Object Lock e encadeamento de hashes) **não está implementada** — `docs/AUDITORIA_LGPD.md`.
- O teste de restauração valida o **procedimento** em ambiente local. Backups gerenciados de produção dependem de plano pago e de configuração externa — `docs/BACKUP.md`. Nada foi contratado.
- Testes de banco com JWT simulado **não** comprovam o MFA; o fluxo real é validado separadamente no GoTrue local.
