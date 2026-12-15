# Auditoria: limitações de proteção e minimização de dados (LGPD)

> Este documento é técnico. A adequação à LGPD (bases legais, prazos de retenção, papéis de controlador/operador,
> relatório de impacto) deve ser validada com assessoria jurídica / encarregado de dados.

## 1. O que o histórico garante hoje
- Gravado **apenas por gatilhos**; usuários da aplicação não têm INSERT/UPDATE/DELETE no `audit_log`.
- Gatilhos bloqueiam UPDATE, DELETE e TRUNCATE para **qualquer** papel, inclusive `service_role` e o dono do banco.
- Leitura restrita à própria organização, com 2FA (aal2).
- Exclusão física de dados de negócio bloqueada; usa-se exclusão lógica (`deleted_at`).

## 2. Limitações (honestas)
- **Superusuário/dono do banco** pode desativar ou remover os gatilhos (`ALTER TABLE … DISABLE TRIGGER`, `DROP TRIGGER`) e então alterar o histórico. Os gatilhos protegem contra erro, bug e abuso das chaves da aplicação — **não** contra um administrador do banco malicioso ou uma credencial de superusuário vazada.
- Quem controla o projeto Supabase (painel, senha do banco) tem esse poder.
- Backups dentro da mesma conta herdam o mesmo risco de controle.
- Registro de eventos de **leitura** (quem consultou o quê) **não** é feito nesta fase.
- O histórico é imutável: dado pessoal gravado nele **não pode ser corrigido ou eliminado** — por isso a minimização abaixo é essencial.

## 3. Proposta: exportação externa protegida (NÃO implementada; exige autorização de custos)
1. **Exportação incremental agendada** das linhas novas do `audit_log` (por `id`) para um destino **fora** do projeto Supabase e fora das credenciais do banco.
2. Destino **append-only**: bucket S3-compatível com **versionamento e Object Lock (modo conformidade)**, credencial de escrita sem permissão de exclusão.
3. **Encadeamento de hashes**: cada lote exportado inclui SHA-256 do lote e o hash do lote anterior; o hash da "cabeça" da cadeia fica registrado em local independente (e-mail do proprietário / repositório privado). Adulteração posterior fica detectável.
4. Opcional (migração futura, aditiva): colunas `prev_hash`/`row_hash` no próprio `audit_log`.
5. **Verificação periódica**: rotina que recalcula a cadeia e compara com a cópia externa; divergência gera alerta.
6. Contas com acesso ao banco: MFA, mínimo necessário, e senha do banco guardada em cofre.

## 4. Minimização de dados no histórico (implementada)
**Antes:** o gatilho gravava a linha inteira (antes/depois): nomes, e-mails, telefones, documentos, endereços, anotações.
**Agora:** cada tabela declara uma **lista de colunas auditáveis**; o resto aparece **apenas como nome da coluna alterada** (`changed_fields`), sem valor.

| Tabela | Valores gravados (antes/depois) |
|---|---|
| organizations | `deleted_at` |
| profiles | `organization_id`, `role`, `is_active`, `deleted_at` |
| clients | `organization_id`, `deleted_at` |
| properties | `organization_id`, `client_id`, `property_type`, `deleted_at` |
| projects | `organization_id`, `property_id`, `status`, `deleted_at` |
| inspections | `organization_id`, `project_id`, `status`, `inspected_at`, `deleted_at` |
| files | `organization_id`, `project_id`, `kind`, `size_bytes`, `deleted_at` |

**Nunca** entram no histórico: nome, e-mail, telefone, CPF/CNPJ, contato, endereço, anotações, resumos, nomes ou caminhos de arquivos.

Dado pessoal que permanece: `actor_id` (identificador interno de quem agiu) — necessário para responsabilização e segurança (LGPD, art. 6º, III e VII; art. 46). Ele não revela nome nem e-mail.

**Garantias testadas:** teste estático impede incluir coluna pessoal na lista (`tests/node/sql-estatico.test.mjs`, executado);
teste no banco procura nome, documento, telefone, e-mail e anotação em **todas as colunas** do `audit_log` (`002_auditoria.test.sql`, depende do CI).

**Pendências para validação jurídica:** prazo de retenção do histórico; política de resposta a pedidos de titulares (como o histórico não contém dados pessoais além do identificador interno, o impacto tende a ser pequeno, mas isso precisa de parecer); e registro das operações de tratamento.
