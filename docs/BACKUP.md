# Estratégia de backup — três componentes distintos

> **Não existe "backup completo" sem os três componentes abaixo.** Cada um tem forma própria de cópia
> e de teste. Só se declara backup completo quando os três foram restaurados **e conferidos**.
> Mesmo assim, há lacunas declaradas (seção "O que NÃO está coberto").

| # | Componente | O que contém | Onde mora | Cópia |
|---|---|---|---|---|
| 1 | **Banco de dados** | Schemas **`public` e `private`** (dados; **funções** como `user_org_id` e `audit_row`; políticas RLS; gatilhos; privilégios; índices; restrições; tipo `app_role`) + **políticas de `storage.objects`** + privilégios padrão e dono/ACL dos schemas | PostgreSQL | `pg_dump` dos dois schemas + exportação SQL das políticas do Storage, dos privilégios padrão e das ACL dos schemas |
| 2 | **Metadados do Storage** | Configuração dos buckets (`public`, `file_size_limit`, `allowed_mime_types`) e o registro de **todos** os objetos (bucket, caminho, tamanho, tipo, `cacheControl`) | PostgreSQL (schema `storage`) | exportação lógica (`buckets.json`, `objetos`) — restaurada pela **API** do Storage |
| 3 | **Conteúdo dos arquivos** | Os bytes de fotos, vídeos, plantas e PDFs | Armazenamento de objetos | download de **todos** os objetos pela API + manifesto SHA-256 |

## Por que o schema `private` é obrigatório no backup
O `private` guarda as funções que sustentam **todas** as políticas RLS e **todos** os gatilhos (autorização por organização e 2FA, auditoria,
bloqueio de exclusão). Um dump só do `public` restaura tabelas cujas políticas e gatilhos apontam para funções inexistentes.
As políticas de `storage.objects` também dependem de `private.user_org_id()` e **não** estão em nenhum dump dos schemas da aplicação —
por isso são exportadas à parte.

## Ponto crítico
Os backups do banco **não incluem o conteúdo dos arquivos**: restaurar só o banco devolve os registros
(`public.files`, `storage.objects`), mas **os arquivos continuam perdidos** se o armazenamento for apagado.

## O que o teste do CI simula e confere (ambiente local descartável)
`scripts/test-backup-restore.sh` simula **perda completa**: apaga `public` **e** `private`, as 3 políticas do Storage, **todos** os arquivos
e o bucket — e **confirma que sumiram** antes de restaurar (sem estruturas intactas que mascarem falhas).
Antes de apagar, confere que o índice do dump contém tudo o que existe no catálogo (funções, tabelas, políticas, gatilhos, schema `private`, tipo).

Restaura em ordem de dependência: privilégios padrão → `pg_restore` (private + public) → ACL/dono dos schemas → políticas do Storage → buckets (API) → arquivos (API).

Compara **antes x depois**, seção por seção (o relatório mostra qual divergiu):
funções (definição, `security definer`, `search_path`, dono) · privilégios de funções · políticas (public e Storage) · gatilhos · privilégios de tabelas e sequências ·
ACL e dono dos schemas · privilégios padrão · colunas · restrições · índices · enum · flags de RLS · dados e sequências de **todas** as tabelas ·
configuração dos buckets · registros de todos os objetos · coerência `public.files` ↔ `storage.objects` · SHA-256 de todos os arquivos (original → backup → restaurado).
Após restaurar, ainda verifica que a exclusão física continua bloqueada e que o `audit_log` continua imutável; o CI então **reexecuta o pgTAP**.

## Contrato dos metadados do Storage
**Preservados e conferidos:** bucket (id, nome, público/privado, limite de tamanho, tipos permitidos), caminho do objeto, tamanho, tipo MIME, `cacheControl`, conteúdo (SHA-256).
**Regenerados pela API ao reenviar (não preservados):** id (UUID) do objeto, `created_at`/`updated_at`/`last_accessed_at`, dono (`owner`), `version`, `eTag`/`lastModified`.
Nenhuma migração do projeto depende desses campos (a aplicação referencia objetos por **caminho**, em `public.files.storage_path`).
**Não coberto:** `user_metadata` (metadados personalizados) — a aplicação não os usa; se passar a usar, o backup precisa ser estendido.

## O que NÃO está coberto (lacunas declaradas)
- **Schema `auth`: usuários e fatores de 2FA (TOTP).** O dump lógico não os leva. Numa perda total, os perfis restaurados ficariam **sem conta de login**. Hoje isso depende dos backups gerenciados do Supabase em produção. Incluí-los exige guardar hashes de senha e segredos TOTP — pede criptografia e custódia próprias (etapa futura, com autorização).
- **Papéis e extensões** do PostgreSQL (da plataforma Supabase) e configurações do projeto (SMTP, URLs, MFA habilitado, limites do Storage).
- **Histórico de migrações** (`supabase_migrations`). Para reconstruir num projeto novo existem dois caminhos: (A) aplicar as migrações do repositório e restaurar só os dados; (B) restaurar `public`+`private` do dump (testado).
- **Nomes de arquivo com caracteres especiais:** o teste cobre espaços e parênteses; nome com acento é tentado, mas só entra se o Storage local aceitar.
- **Escala:** o teste usa 4 arquivos (≤256 KB). Não prova desempenho nem restauração de milhares de objetos ou arquivos grandes.
- **Backups gerenciados de produção e restauração de produção:** nada foi configurado, contratado ou testado.

## Proposta para produção (NADA disso foi contratado ou ativado — exige sua autorização de custos)
1. **Banco:** backups diários gerenciados do Supabase; recuperação a um ponto no tempo (PITR) exige plano pago.
2. **Cópia externa do banco:** `pg_dump` agendado de `public` e `private` (+ políticas do Storage) para um destino seu, criptografado.
3. **Conteúdo dos arquivos:** rotina agendada que copia os objetos do Storage para um bucket externo **com versionamento e Object Lock**, com manifesto SHA-256.
4. **Auth/2FA:** definir estratégia própria (backup gerenciado e/ou exportação criptografada).
5. **Teste de restauração periódico** (mensal) em ambiente separado, com o mesmo roteiro do CI.

## Segurança do próprio teste destrutivo
O script só roda se **todas** as travas passarem: frase de autorização explícita (`LV_CONFIRMA_DESTRUICAO_LOCAL`); nenhuma variável de conexão externa
(`DATABASE_URL`, `PGHOST`…); contêiner `supabase_db_lv-intelligence` em execução com imagem `supabase/postgres`; API em `127.0.0.1`/`localhost`;
banco com as migrações deste projeto; **nenhum dado de negócio além do que o teste cria**; **Storage só com o bucket do projeto e objetos do teste** (novo — o escopo agora abrange todo o Storage);
e, fora do CI, confirmação digitada em terminal. A verificação de descartabilidade roda no início **e de novo imediatamente antes de destruir**.
As recusas são executadas automaticamente (`tests/node/guards.test.mjs`) e o desenho do script é verificado por `tests/node/backup-estatico.test.mjs`.
