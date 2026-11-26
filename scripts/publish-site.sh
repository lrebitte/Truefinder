#!/bin/bash
# Envia a pasta site/ para o repositório do site (lrebitte/truefinder-site).
# O Replit busca de lá: depois é só "Pull" e "Redeploy" no Replit.
#
#   ./scripts/publish-site.sh "mensagem opcional"
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/Config/release.env"
SITE_REPO_DIR="${SITE_REPO_DIR:-$HOME/Developer/truefinder-site}"
MSG="${1:-Atualiza o site}"

if [[ ! -d "$SITE_REPO_DIR/.git" ]]; then
  git clone -q "https://github.com/$SITE_REPO.git" "$SITE_REPO_DIR"
fi
cd "$SITE_REPO_DIR"
git pull -q --rebase || true
# Copia o site (mantém .replit, README e .git do repositório do site)
rsync -a --delete --exclude ".git" --exclude ".replit" --exclude "README.md" --exclude ".gitignore" --exclude ".DS_Store" \
  "$ROOT/site/" "$SITE_REPO_DIR/"
git add -A
if git diff --cached --quiet; then
  echo "ℹ️  O site já está atualizado no GitHub."
  exit 0
fi
git commit -q -m "$MSG"
git push -q
echo "✅ Site enviado para github.com/$SITE_REPO — no Replit: Pull e depois Redeploy."
