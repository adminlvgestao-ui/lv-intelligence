# Passo a passo — colocar o projeto no GitHub e rodar todos os testes

Você **não precisa instalar nada nem usar comandos**. O GitHub executa os testes sozinho.
**Custo desta etapa: R$ 0** (conta gratuita do GitHub; confirme os limites vigentes do plano gratuito em github.com/pricing).

## 1. Criar a conta e o repositório
1. Acesse **github.com** e crie uma conta (ou entre na sua).
2. Clique em **New repository** (botão verde ou o **+** no topo).
3. Nome: `lv-intelligence`. Marque **Private** (privado). Não marque README nem .gitignore. Clique **Create repository**.

## 2. Enviar os arquivos
1. Descompacte o projeto no seu computador.
2. Na página do repositório vazio, clique em **uploading an existing file**.
3. Arraste **o conteúdo da pasta** `lv-intelligence` (pastas `src`, `supabase`, `scripts`, `tests`, `docs`, `public` e os arquivos soltos).
4. Clique em **Commit changes**.

### Arquivos/pastas que começam com ponto (podem não ser arrastados)
O computador costuma esconder `.github`, `.gitignore` e `.env.example`. Se não aparecerem no repositório:
1. No repositório, **Add file → Create new file**.
2. No campo de nome digite `.github/workflows/ci.yml` (as barras criam as pastas) e cole o conteúdo do arquivo `ci.yml` do projeto. **Commit changes**.
3. Repita para `.gitignore` e `.env.example`.

> O arquivo `.github/workflows/ci.yml` é o mais importante: sem ele os testes não rodam.

## 3. Ver o resultado dos testes
1. Clique na aba **Actions** do repositório.
2. Abra a execução mais recente de **CI — verificação completa** (leva alguns minutos).
3. ✅ verde = todos os testes passaram. ❌ vermelho = clique na etapa que falhou, copie o texto do erro e me envie.

**Não considere a Etapa 1.1 concluída antes disso.** Qualquer falha será corrigida por mim antes de avançarmos.

## O que vem depois (ainda NÃO feito)
- Etapa 1.2: login, 2FA, recuperação de senha e painel.
- Criar o projeto no Supabase e publicar na Vercel — **antes de ativar qualquer recurso pago, apresento os custos e peço sua autorização.**

## Observação sobre o teste destrutivo
O CI executa um teste que **apaga e restaura o banco LOCAL do próprio CI** (um ambiente temporário que some ao fim da execução).
Ele exige autorização explícita embutida no `ci.yml` e **recusa rodar** em qualquer outro lugar. Nunca o execute contra um banco real.
