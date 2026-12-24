#!/usr/bin/env bash
# Vigilância da aplicação (ADR 010). Roda como root, a cada 30 s, por um timer do systemd.
# Duas falhas seguidas = queda. Avisa antes de agir. Faz rollback uma única vez, só se houve
# deploy recente e os pods novos não ficaram prontos. Qualquer outra causa: só avisa.
set -u
umask 022

DIR="${AGENTE_DIR:-/opt/agente}"
ESTADO="${AGENTE_ESTADO:-/var/lib/agente}"
# shellcheck disable=SC1091
[ -r "$DIR/watch.env" ] && . "$DIR/watch.env"

NS="${NS:-encontros-tech}"
DEPLOY="${DEPLOY:-encontros-tech}"
LABEL="${LABEL:-app.kubernetes.io/name=encontros-tech}"
JANELA_MIN="${JANELA_MIN:-15}"          # o que conta como "deploy recente"
FALHAS_MIN="${FALHAS_MIN:-2}"           # verificações seguidas com falha
LEMBRETE_S="${LEMBRETE_S:-600}"         # repete o aviso enquanto estiver fora do ar
MODO_TESTE="${MODO_TESTE:-0}"           # 1 = decide, avisa, mas não executa o rollback
KC_LEITURA="$DIR/leitura.kubeconfig"
KC_ROLLBACK="$DIR/rollback.kubeconfig"

mkdir -p "$ESTADO"
log() { echo "watch: $*"; }

avisar() {
  log "aviso: $1"
  [ -n "${TELEGRAM_BOT_TOKEN:-}" ] && [ -n "${TELEGRAM_CHAT_ID:-}" ] || return 0
  # a URL com o token vai por stdin do curl, não pela linha de comando
  curl -sS -m 10 -o /dev/null -K - --data-urlencode "chat_id=$TELEGRAM_CHAT_ID" \
    --data-urlencode "text=$1" <<CFG || log "falha ao avisar no Telegram"
url = "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage"
CFG
}

ler() { cat "$ESTADO/$1" 2>/dev/null || echo "${2:-0}"; }

ip_da_app() {
  local ip
  ip=$(kubectl --kubeconfig "$KC_LEITURA" -n "$NS" get svc "$DEPLOY" \
        -o jsonpath='{.status.loadBalancer.ingress[0].ip}' --request-timeout=10s 2>/dev/null)
  if [ -n "$ip" ]; then echo "$ip" > "$ESTADO/ip"; echo "$ip"; else ler ip ""; fi
}

saude() {  # imprime o código HTTP de /health/ready
  local ip; ip="$(ip_da_app)"
  [ -n "$ip" ] || { echo 000; return; }
  local c; c=$(curl -s -m 5 -o /dev/null -w '%{http_code}' "http://$ip/health/ready")
  echo "${c:-000}"
}

# Decide se houve deploy recente com os pods novos falhando. Imprime: recente=0|1 motivo=...
analisar() {
  kubectl --kubeconfig "$KC_ROLLBACK" -n "$NS" get rs -l "$LABEL" -o json --request-timeout=15s > "$ESTADO/rs.json" 2>/dev/null || { echo "recente=0 motivo=sem_acesso_ao_cluster"; return; }
  kubectl --kubeconfig "$KC_ROLLBACK" -n "$NS" get deploy "$DEPLOY" -o json --request-timeout=15s > "$ESTADO/deploy.json" 2>/dev/null || { echo "recente=0 motivo=sem_acesso_ao_cluster"; return; }
  kubectl --kubeconfig "$KC_ROLLBACK" -n "$NS" get pods -l "$LABEL" -o json --request-timeout=15s > "$ESTADO/pods.json" 2>/dev/null || echo '{"items":[]}' > "$ESTADO/pods.json"
  python3 - "$ESTADO/rs.json" "$ESTADO/deploy.json" "$ESTADO/pods.json" "$JANELA_MIN" <<'PY'
import json, sys, datetime as dt
rs = json.load(open(sys.argv[1]))["items"]; dep = json.load(open(sys.argv[2]))
pods = json.load(open(sys.argv[3]))["items"]; janela = int(sys.argv[4])
rev = dep["metadata"]["annotations"].get("deployment.kubernetes.io/revision")
atual = next((r for r in rs if r["metadata"]["annotations"].get("deployment.kubernetes.io/revision") == rev), None)
if not atual: print("recente=0 motivo=sem_revisao_atual"); sys.exit()
def ts(s): return dt.datetime.strptime(s, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=dt.timezone.utc)
# O Kubernetes reaproveita um ReplicaSet antigo quando o template volta a ser idêntico a um já usado.
# Por isso a hora do deploy vem do pod mais antigo da revisão atual, não da criação do ReplicaSet.
dos_pods = [ts(p["metadata"]["creationTimestamp"]) for p in pods
            if any(o.get("name") == atual["metadata"]["name"] for o in p["metadata"].get("ownerReferences", []))]
criado = min(dos_pods) if dos_pods else ts(atual["metadata"]["creationTimestamp"])
idade = (dt.datetime.now(dt.timezone.utc) - criado).total_seconds() / 60
quer = dep["spec"].get("replicas", 1); prontas = dep["status"].get("readyReplicas", 0)
anteriores = [r for r in rs if r is not atual and int(r["metadata"]["annotations"].get("deployment.kubernetes.io/revision", 0)) < int(rev)]
if idade > janela: print(f"recente=0 motivo=deploy_antigo idade_min={idade:.0f} base={'pods' if dos_pods else 'replicaset'}")
elif prontas >= quer: print(f"recente=0 motivo=pods_novos_prontos idade_min={idade:.0f}")
elif not anteriores: print(f"recente=0 motivo=sem_revisao_anterior idade_min={idade:.0f}")
else: print(f"recente=1 motivo=deploy_recente_com_pods_falhando idade_min={idade:.0f} revisao={rev} base={'pods' if dos_pods else 'replicaset'}")
PY
}

agora=$(date +%s)
codigo="$(saude)"

if [ "$codigo" = "200" ]; then
  if [ -f "$ESTADO/incidente" ]; then
    desde=$(cat "$ESTADO/incidente"); dur=$(( agora - desde ))
    [ -f "$ESTADO/rollback_feito" ] || avisar "Vigia: a aplicação voltou a responder sozinha, após $(( dur / 60 )) min $(( dur % 60 )) s."
    rm -f "$ESTADO/incidente" "$ESTADO/rollback_feito" "$ESTADO/lembrete"
  fi
  echo 0 > "$ESTADO/falhas"; exit 0
fi

falhas=$(( $(ler falhas) + 1 )); echo "$falhas" > "$ESTADO/falhas"
log "falha $falhas (HTTP $codigo)"
[ "$falhas" -ge "$FALHAS_MIN" ] || exit 0

if [ -f "$ESTADO/incidente" ]; then   # incidente já aberto: só lembra de tempos em tempos
  [ $(( agora - $(ler lembrete) )) -ge "$LEMBRETE_S" ] && {
    desde=$(cat "$ESTADO/incidente"); echo "$agora" > "$ESTADO/lembrete"
    avisar "Vigia: a aplicação continua fora do ar há $(( (agora - desde) / 60 )) min (HTTP $codigo)."$'\n'"Ação (você): necessita intervenção urgente."; }
  exit 0
fi

echo "$agora" > "$ESTADO/incidente"; echo "$agora" > "$ESTADO/lembrete"
avisar "Vigia: a aplicação não responde (HTTP $codigo, $falhas verificações seguidas). Verificando se foi um deploy recente."

resultado="$(analisar)"; log "análise: $resultado"
case "$resultado" in
  recente=1*)
    if [ "$MODO_TESTE" = "1" ]; then
      avisar "Vigia: MODO TESTE: faria o rollback do deploy ($resultado). Nada foi alterado."; exit 0
    fi
    avisar "Vigia: deploy recente com pods falhando. Fazendo rollback para a revisão anterior."
    : > "$ESTADO/rollback_feito"
    kubectl --kubeconfig "$KC_ROLLBACK" -n "$NS" rollout undo "deployment/$DEPLOY" --request-timeout=20s \
      && kubectl --kubeconfig "$KC_ROLLBACK" -n "$NS" rollout status "deployment/$DEPLOY" --timeout=120s
    for _ in $(seq 1 12); do
      [ "$(saude)" = "200" ] && { ok=1; break; }; sleep 10
    done
    fim=$(date +%s)
    if [ "${ok:-0}" = "1" ]; then
      avisar "Vigia: restabelecida por rollback em $(( (fim - agora) / 60 )) min $(( (fim - agora) % 60 )) s desde o alerta. A main ainda tem a mudança com problema; o agente vai preparar a PR que a reverte."
    else
      avisar "Vigia: o rollback foi feito, mas a aplicação ainda não responde. Parei aqui."$'\n'"Ação (você): necessita intervenção urgente."
    fi
    printf '{"inicio":%s,"acao":"rollback","analise":"%s","restabelecida":%s}\n' "$agora" "$resultado" "$([ "${ok:-0}" = 1 ] && echo true || echo false)" > "$ESTADO/incidente.json"
    ;;
  *)
    avisar "Vigia: não achei deploy recente com pods novos falhando. Não fiz rollback e não alterei nada."
    printf '{"inicio":%s,"acao":"nenhuma","analise":"%s"}\n' "$agora" "$resultado" > "$ESTADO/incidente.json"
    ;;
esac
