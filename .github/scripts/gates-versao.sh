#!/usr/bin/env bash
# GATE-004 e GATE-005 de docs/pipeline.md.
# Uso: gates-versao.sh [SHA_BASE]   (variável IMAGEM obrigatória, ex.: dono/imagem)
# Sem SHA_BASE (disparo manual) a imagem é considerada inalterada.
set -euo pipefail

IMAGEM="${IMAGEM:?defina IMAGEM}"
BASE="${1:-}"

falha() { echo "::error::$*"; exit 1; }

versao="$(sed -nE 's/^version = "([^"]+)"/\1/p' pyproject.toml | head -n 1)"
[[ "$versao" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || falha "versão inválida no pyproject.toml: '${versao}'"
hifen="${versao//./-}"

# GATE-005: a versão dos manifestos é igual à do projeto
divergentes=0
while read -r achada; do
  [[ "$achada" == "$versao" ]] || { echo "::error::manifesto com versão ${achada}, projeto com ${versao}"; divergentes=1; }
done < <(grep -rhoE "image: ${IMAGEM}:[^[:space:]]+" k8s | sed -E 's/.*://')
while read -r achada; do
  [[ "$achada" == "$versao" ]] || { echo "::error::label de versão ${achada}, projeto com ${versao}"; divergentes=1; }
done < <(grep -rhoE 'app.kubernetes.io/version: "[^"]+"' k8s | sed -E 's/.*"([^"]+)"/\1/')
grep -q "name: encontros-tech-migrate-${hifen}\$" k8s/20-migration-job.yaml \
  || { echo "::error::nome do Job de migration não termina em ${hifen}"; divergentes=1; }
(( divergentes == 0 )) || falha "GATE-005: versão dos manifestos diferente de ${versao}"
echo "GATE-005 ok: manifestos em ${versao}"

# A imagem muda quando algo do contexto de build muda
mudou=false
if [[ -n "$BASE" && ! "$BASE" =~ ^0+$ ]]; then
  git diff --quiet "$BASE" HEAD -- Dockerfile .dockerignore pyproject.toml uv.lock alembic.ini src || mudou=true
fi

# GATE-004: imagem nova exige tag nova; imagem inalterada exige tag já publicada
codigo="$(curl -sS -o /dev/null -w '%{http_code}' "https://hub.docker.com/v2/repositories/${IMAGEM}/tags/${versao}")"
case "$codigo" in 200) existe=true ;; 404) existe=false ;; *) falha "consulta ao Docker Hub devolveu HTTP ${codigo}" ;; esac
if [[ "$mudou" == true && "$existe" == true ]]; then
  falha "GATE-004: a imagem mudou, mas a tag ${versao} já existe no registry. Suba a versão (docs/trd.md)."
fi
if [[ "$mudou" == false && "$existe" == false ]]; then
  falha "GATE-004: a imagem não mudou, mas a tag ${versao} não existe no registry."
fi
echo "GATE-004 ok: imagem mudou=${mudou}, tag ${versao} existe=${existe}"

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  { echo "versao=${versao}"; echo "imagem-mudou=${mudou}"; } >> "$GITHUB_OUTPUT"
fi
