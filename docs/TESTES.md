# Matriz de testes — o que foi executado de verdade e o que não foi

Legenda: ✅ executado e passou · ⏳ escrito, **não executado** (depende do GitHub Actions / Supabase local) · 🚫 ainda não existe.

## Executados no ambiente de revisão (Node, sem Docker/PostgreSQL)
| Teste | Resultado |
|---|---|
| 49 testes `node:test` (`tests/node/`): planos pgTAP = nº de asserções; migrações sem comandos destrutivos; RLS em toda tabela; auditoria sem colunas pessoais; recusas dos scripts perigosos; ordem do provisionamento (com Supabase falso); TOTP pelos vetores da RFC 6238; **desenho do script de backup** (public+private, perda completa, ordem de restauração, buckets, escopo total, travas) e **funções puras do script executadas** (parser do índice do `pg_restore -l`, URL, JSON de buckets) | ✅ 49/49 |
| Mutações no script de backup (reintroduzir cada defeito apontado na auditoria): dump só de `public`; desastre sem `drop schema private`; `buckets.json` sem uso; escopo restrito ao prefixo de teste; sem desastre das políticas do Storage; sem a trava da frase | ✅ todas reprovadas pelos testes (a última, também pelo teste executável de recusa) |
| Sintaxe: TypeScript, `.mjs`, `bash -n`, YAML do CI, TOML | ✅ |

## Dependem do GitHub Actions (Supabase local + PostgreSQL real) — **nenhum executado ainda**
| Teste | Tipo de 2FA |
|---|---|
| pgTAP 001/002/003 (RLS, isolamento, auditoria, storage, dashboard) | ⏳ **JWT SIMULADO** (claim `aal` injetado) — prova que o banco exige `aal2`; **não** prova o fluxo de MFA |
| `test-mfa-real.mjs`: login, cadastro do TOTP, código errado recusado, código certo → JWT `aal2` emitido pelo GoTrue, dados liberados, token antigo sem acesso, novo login volta a exigir 2º fator | ⏳ **FLUXO REAL** (GoTrue local) |
| Provisionamento real, cadastro público bloqueado, segundo admin recusado **sem conta convidada sobrando** | ⏳ |
| Migração 0004 aplicada sobre banco com dados (dados idênticos; índice criado; reaplicar é inócuo) | ⏳ |
| **Backup e restauração com perda completa** (public, private, políticas do Storage, buckets e arquivos apagados; banco + metadados + conteúdo restaurados e comparados antes x depois) — `test-backup-restore.sh` | ⏳ **não executado** |
| `npm run typecheck`, `vitest`, `next build` | ⏳ (dependências não instaláveis aqui) |

## Declarações que NÃO podem ser feitas ainda
- "2FA funcional": o banco **exige** aal2 (testado com JWT simulado, a confirmar no CI) e o fluxo real será testado contra o GoTrue local (a confirmar no CI). **A tela de cadastro/verificação do 2FA ainda não existe (Etapa 1.2)** e o MFA **não foi testado no Supabase de produção/nuvem**.
- "Backup completo / restauração validada": só após o ciclo completo (backup → destruição → restauração → comparação) **executar e passar** no CI. Mesmo então: o schema `auth` (usuários e 2FA) está **fora** do backup e produção continua sem backup configurado — ver `BACKUP.md`.
- O script de backup nunca foi executado contra `pg_dump`/`pg_restore`/Storage reais: a ordem de restauração, o formato do índice do dump e os detalhes da API do Storage só serão confirmados no CI.
- "Auditoria à prova de superusuário": **não é**; ver `AUDITORIA_LGPD.md`.
- Nenhum SQL foi executado em PostgreSQL por mim. Erros de sintaxe ou de comportamento só aparecerão no CI.
