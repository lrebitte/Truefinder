# Site truefinder.app e downloads

## Onde fica cada coisa
| O quê | Onde | Público? |
|---|---|---|
| Código do app | `lrebitte/Truefinder` | Privado |
| Site (HTML/CSS/JS) | `lrebitte/truefinder-site`, publicado no Replit (truefinder.app) | Privado (o site é público) |
| Instaladores e atualizações | `lrebitte/Truefinder-releases` (só arquivos: `downloads/`, `updates/`, `latest.json`) | Público |

- **Botão Baixar do site:** `https://raw.githubusercontent.com/lrebitte/Truefinder-releases/main/downloads/Truefinder.dmg` (sempre a última versão).
- **Atualização automática dos apps:** `https://raw.githubusercontent.com/lrebitte/Truefinder-releases/main/updates/appcast.xml`.
- O site lê `latest.json` do repositório público e **mostra a versão nova sozinho**.

## A cada versão nova (eu faço)
```bash
./scripts/release.sh 1.0.2 "O que mudou"
```
Compila, assina, notariza e publica os arquivos no repositório público. **Não precisa mexer no Replit.**

## Quando o site mudar (textos, telas)
```bash
./scripts/publish-site.sh "o que mudou"
```
Depois, no Replit: **Git → Pull** e **Redeploy**.

## Replit
- Repositório: `lrebitte/truefinder-site`, branch `main`.
- Deploy: **Static**, pasta `/` (já vem no `.replit`), **público** (sem "Private deployment").
- Domínios: `truefinder.app` (e `www.truefinder.app`).

## Transição (só uma vez)
As versões 1.0.0 e 1.0.1 procuram atualizações nas releases do GitHub. A 1.0.2 deve sair também por lá, como ponte:
```bash
BRIDGE_GITHUB=1 ./scripts/release.sh 1.0.2 "..."
```
Depois disso, as releases do GitHub (com os links "Source code") podem ser apagadas.
