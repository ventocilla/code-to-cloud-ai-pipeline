#!/usr/bin/env bash
# Roda como azureuser (sem root), iniciado por agente-ia.path quando o vigia grava o incidente (ADR 010).
# O script faz a parte mecânica; o modelo só raciocina: recebe os fatos e devolve um JSON de texto.
# IA_DRY_RUN=1 ensaia sem enviar branch nem abrir PR (as mensagens saem com o prefixo [ENSAIO]).
set -u
AQUI="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
IA="$AQUI/ia"
INC="${INCIDENTE:-/var/lib/agente/incidente.json}"
HERMES="${HERMES:-$HOME/.local/bin/hermes}"
ENVF="${HERMES_ENV:-$HOME/.hermes/.env}"
REPO="${REPO_DIR:-$HOME/code-to-cloud-ai-pipeline}"
SLUG="${REPO_SLUG:-ventocilla/code-to-cloud-ai-pipeline}"
DRY="${IA_DRY_RUN:-0}"
PREFIXO=""; [ "$DRY" = "1" ] && PREFIXO="[ENSAIO] "
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export REPO_SLUG="$SLUG" IA_DRY_RUN="$DRY" HERMES_ENV="$ENVF"
[ -r "$INC" ] || exit 0

avisar() {
  local token chat
  token=$(grep -m1 '^TELEGRAM_BOT_TOKEN=' "$ENVF" | cut -d= -f2-)
  chat=$(grep -m1 '^TELEGRAM_ALLOWED_USERS=' "$ENVF" | cut -d= -f2- | cut -d, -f1)
  echo "ia: aviso: ${PREFIXO}$1"
  [ -n "$token" ] && [ -n "$chat" ] || return 0
  curl -sS -m 10 -o /dev/null -K - --data-urlencode "chat_id=$chat" --data-urlencode "text=${PREFIXO}$1" <<CFG || echo "ia: falha ao avisar no Telegram"
url = "https://api.telegram.org/bot${token}/sendMessage"
CFG
}

campo() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1]))
for k in sys.argv[2].split("."): d=d.get(k) if isinstance(d,dict) else None
print("" if d is None else d)' "$1" "$2"; }

# repositório atualizado na main (clone do próprio agente), sem branches antigas do agente
if [ ! -d "$REPO/.git" ]; then gh repo clone "$SLUG" "$REPO" -- -q || { avisar "Não consegui clonar o repositório para investigar."; exit 1; }; fi
git -C "$REPO" fetch -q origin && git -C "$REPO" checkout -q main && git -C "$REPO" reset -q --hard origin/main
git -C "$REPO" for-each-ref --format='%(refname:short)' 'refs/heads/agente/*' | while read -r b; do git -C "$REPO" branch -q -D "$b"; done
git -C "$REPO" config user.name "agente-hermes"
uid=$(gh api user -q .id 2>/dev/null); login=$(gh api user -q .login 2>/dev/null)
[ -n "$uid" ] && git -C "$REPO" config user.email "${uid}+${login}@users.noreply.github.com"

avisar "Estou investigando a causa. Aviso quando terminar."

# 1) fatos, sem modelo
python3 "$IA/coletar.py" "$INC" "$REPO" "$TMP/fatos.json" || { avisar "Não consegui coletar os fatos do incidente."; exit 1; }

# 2) o modelo só raciocina
python3 - "$IA/pedido.tpl.md" "$TMP/fatos.json" "$TMP/pedido.txt" <<'PY'
import sys
t = open(sys.argv[1]).read(); f = open(sys.argv[2]).read()
open(sys.argv[3], "w").write(t.replace("{{FATOS}}", f))
PY
chamar_modelo() {
  if [ "${IA_MODO:-hermes}" = "hermes" ]; then
    timeout 240 "$HERMES" chat -Q -t "${IA_TOOLSETS:-todo}" --max-turns 3 --query-file "$TMP/pedido.txt" > "$TMP/saida.txt" 2>&1
    python3 "$IA/validar_modelo.py" "$TMP/saida.txt" > "$TMP/modelo.json" 2>/dev/null && return 0
    echo "ia: o Hermes não devolveu um JSON válido; tentando a API direta"
  fi
  python3 "$IA/modelo_api.py" "$TMP/pedido.txt" > "$TMP/saida_api.txt" 2>/dev/null \
    && python3 "$IA/validar_modelo.py" "$TMP/saida_api.txt" > "$TMP/modelo.json" 2>/dev/null
}
if ! chamar_modelo; then
  echo "ia: modelo indisponível; seguindo com texto padrão"
  cat > "$TMP/modelo.json" <<'J'
{"resumo":"Diagnóstico do modelo indisponível; segui a regra: houve rollback e há um merge candidato em k8s/.","causa":"não verificado","por_que_gates_nao_pegaram":"não verificado"}
J
fi
resumo=$(campo "$TMP/modelo.json" resumo)

# 3) a decisão e a ação são regras do script
acao=$(campo "$INC" acao); cand=$(campo "$TMP/fatos.json" repositorio.candidato.sha)
URGENTE="Ação: necessita merge urgente. Até o merge, a main continua com a mudança errada e um novo deploy repete a queda."
if [ "$acao" = "rollback" ] && [ -n "$cand" ]; then
  url=$(bash "$IA/abrir-pr.sh" "$REPO" "$TMP/fatos.json" "$TMP/modelo.json" "$TMP/pr" | grep '^PR_URL=' | tail -1 | cut -d= -f2-)
  if [ -n "$url" ]; then
    avisar "Diagnóstico: $resumo"$'\n'"PR de correção aberta pelo agente: $url"$'\n'"$URGENTE"
  elif [ "$DRY" = "1" ]; then
    avisar "Diagnóstico: $resumo"$'\n'"PR de correção: (ensaio, não aberta). Corpo em $TMP/pr/corpo-pr.md"$'\n'"$URGENTE"
    [ -r "$TMP/pr/corpo-pr.md" ] && { echo "----- corpo da PR (ensaio) -----"; cat "$TMP/pr/corpo-pr.md"; }
  else
    avisar "Diagnóstico: $resumo"$'\n'"Não consegui abrir a PR de correção (veja: journalctl -u agente-ia.service)."$'\n'"Ação: preciso de você, a main segue com a mudança errada."
  fi
else
  motivo="não houve rollback"; [ "$acao" = "rollback" ] && motivo="não achei um merge recente em k8s/ para reverter"
  avisar "Diagnóstico: $resumo"$'\n'"Não abri PR: $motivo."$'\n'"Ação: decisão sua."
fi
exit 0
