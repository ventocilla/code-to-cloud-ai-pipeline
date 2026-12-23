#!/usr/bin/env bash
# Roda como azureuser (sem root), iniciado por agente-ia.path quando o vigia grava o incidente (ADR 010).
# Pede ao Hermes que investigue e abra a PR de correção, e avisa o resultado no Telegram.
set -u
INC="${INCIDENTE:-/var/lib/agente/incidente.json}"
HERMES="${HERMES:-$HOME/.local/bin/hermes}"
ENVF="${HERMES_ENV:-$HOME/.hermes/.env}"
REPO="${REPO_DIR:-$HOME/code-to-cloud-ai-pipeline}"
SLUG="${REPO_SLUG:-ventocilla/code-to-cloud-ai-pipeline}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
[ -r "$INC" ] || exit 0

avisar() {
  local token chat
  token=$(grep -m1 '^TELEGRAM_BOT_TOKEN=' "$ENVF" | cut -d= -f2-)
  chat=$(grep -m1 '^TELEGRAM_ALLOWED_USERS=' "$ENVF" | cut -d= -f2- | cut -d, -f1)
  echo "ia: aviso: $1"
  [ -n "$token" ] && [ -n "$chat" ] || return 0
  curl -sS -m 10 -o /dev/null -K - --data-urlencode "chat_id=$chat" --data-urlencode "text=$1" <<CFG || echo "ia: falha ao avisar no Telegram"
url = "https://api.telegram.org/bot${token}/sendMessage"
CFG
}

# repositório atualizado na main (clone do próprio agente)
if [ ! -d "$REPO/.git" ]; then gh repo clone "$SLUG" "$REPO" -- -q || { avisar "Não consegui clonar o repositório para investigar."; exit 1; }; fi
git -C "$REPO" fetch -q origin && git -C "$REPO" checkout -q main && git -C "$REPO" reset -q --hard origin/main
# apaga branches locais antigas do agente, para não colidir com um novo nome
git -C "$REPO" for-each-ref --format='%(refname:short)' 'refs/heads/agente/*' | while read -r b; do git -C "$REPO" branch -q -D "$b"; done
git -C "$REPO" config user.name "agente-hermes"
uid=$(gh api user -q .id 2>/dev/null); login=$(gh api user -q .login 2>/dev/null)
[ -n "$uid" ] && git -C "$REPO" config user.email "${uid}+${login}@users.noreply.github.com"

inicio_leg=$(python3 -c 'import json,sys,datetime as d;j=json.load(open(sys.argv[1]));print(d.datetime.fromtimestamp(j["inicio"],d.timezone.utc).strftime("%d/%m/%Y %H:%M:%S UTC"))' "$INC" 2>/dev/null || echo "desconhecido")

cat > "$TMP/pedido.txt" <<EOF2
Use a skill tratar-queda. Incidente gravado pelo vigia:
$(cat "$INC")
Horário do início (UTC): $inicio_leg

O repositório está em $REPO, na main atualizada. O cluster é consultado com o kubectl já configurado (somente leitura).
Termine com as linhas RESUMO: e, se abrir PR, PR:, como a skill pede.
EOF2

avisar "Estou investigando a causa. Aviso quando terminar."
timeout 420 "$HERMES" chat -Q -s tratar-queda -t terminal,file --max-turns 30 --query-file "$TMP/pedido.txt" > "$TMP/saida.txt" 2>&1
rc=$?
resumo=$(grep -E '^RESUMO:' "$TMP/saida.txt" | tail -1 | sed 's/^RESUMO:[[:space:]]*//' | cut -c1-400)
pr=$(grep -oE 'https://github.com/[^ )>"]+/pull/[0-9]+' "$TMP/saida.txt" | tail -1)

if [ -n "$pr" ]; then
  avisar "Diagnóstico: ${resumo:-sem resumo}"$'\n'"PR de correção aberta pelo agente: $pr"$'\n'"O merge é seu."
elif [ -n "$resumo" ]; then
  avisar "Diagnóstico: $resumo"$'\n'"Não abri PR."
else
  avisar "Não consegui concluir o diagnóstico (código $rc). Veja o log: journalctl -u agente-ia.service"
fi
exit 0
