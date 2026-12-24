#!/usr/bin/env bash
# Teste local do vigia (watch.sh), sem cluster nem Telegram reais (ADR 010).
# Cobre, em especial, o ReplicaSet reaproveitado: template idêntico a um já usado volta a um RS antigo.
set -u
AQUI="$(cd "$(dirname "$0")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/dir" "$T/estado" "$T/fix"
ok=0; falhou=0
checar() { if eval "$2"; then echo "  ok: $1"; ok=$((ok+1)); else echo "  FALHOU: $1"; falhou=$((falhou+1)); fi; }

cat > "$T/bin/kubectl" <<'K'
#!/usr/bin/env bash
case "$*" in
 *"get svc"*) printf 10.0.0.1;;
 *"get rs"*) cat "$FIX/rs.json";;
 *"get deploy"*) cat "$FIX/deploy.json";;
 *"get pods"*) cat "$FIX/pods.json";;
 *rollout*) echo "rollout $*" >> "$FIX/acoes.txt";;
esac
K
cat > "$T/bin/curl" <<'K'
#!/usr/bin/env bash
if printf '%s\n' "$@" | grep -qx -- '-K'; then
  cat > /dev/null
  for x in "$@"; do [[ $x == text=* ]] && printf '%s\n---\n' "${x#text=}" >> "$FIX/telegram.txt"; done
else
  printf 000
fi
K
chmod +x "$T/bin/"*

# gerar RS_IDADE_MIN PODS_IDADE_MIN|nenhum PRONTAS [sem_anterior]
gerar() {
  python3 - "$T/fix" "$@" <<'PY'
import datetime as dt, json, sys
d, rs_min, pods_min, prontas = sys.argv[1], int(sys.argv[2]), sys.argv[3], int(sys.argv[4])
sem_anterior = len(sys.argv) > 5
agora = dt.datetime.now(dt.timezone.utc)
iso = lambda m: (agora - dt.timedelta(minutes=m)).strftime("%Y-%m-%dT%H:%M:%SZ")
rs = [{"metadata": {"name": "rs-novo", "annotations": {"deployment.kubernetes.io/revision": "8"}, "creationTimestamp": iso(rs_min)}}]
if not sem_anterior:
    rs.append({"metadata": {"name": "rs-bom", "annotations": {"deployment.kubernetes.io/revision": "7"}, "creationTimestamp": iso(9999)}})
json.dump({"items": rs}, open(d + "/rs.json", "w"))
json.dump({"metadata": {"annotations": {"deployment.kubernetes.io/revision": "8"}}, "spec": {"replicas": 2}, "status": {"readyReplicas": prontas}}, open(d + "/deploy.json", "w"))
pods = [] if pods_min == "nenhum" else [{"metadata": {"name": f"p{i}", "creationTimestamp": iso(int(pods_min)), "ownerReferences": [{"name": "rs-novo"}]}} for i in range(2)]
json.dump({"items": pods}, open(d + "/pods.json", "w"))
PY
}
rodar() {  # nome, argumentos de gerar...
  local nome="$1"; shift; echo "== $nome"
  rm -rf "$T/estado/"* "$T/fix/telegram.txt" "$T/fix/acoes.txt"; gerar "$@"
  env PATH="$T/bin:$PATH" FIX="$T/fix" AGENTE_DIR="$T/dir" AGENTE_ESTADO="$T/estado" MODO_TESTE=1 FALHAS_MIN=1 \
      TELEGRAM_BOT_TOKEN=t TELEGRAM_CHAT_ID=1 bash "$AQUI/watch.sh" > "$T/saida.log" 2>&1
}
analise() { grep -m1 '^watch: análise:' "$T/saida.log"; }

rodar "1. ReplicaSet reaproveitado (RS de 20 h, pods novos de 1 min, sem prontos)" 1244 1 0
checar "vê deploy recente pela idade dos pods" 'analise | grep -q "recente=1.*base=pods"'
checar "avisa como Vigia que faria o rollback" 'grep -q "^Vigia: MODO TESTE: faria o rollback" "$T/fix/telegram.txt"'

rodar "2. Deploy antigo de verdade (RS e pods de 20 h)" 1244 1244 0
checar "não é deploy recente" 'analise | grep -q "deploy_antigo"'
checar "avisa que não fez rollback, como Vigia" 'grep -q "^Vigia: não achei deploy recente com pods novos falhando. Não fiz rollback" "$T/fix/telegram.txt"'

rodar "3. Deploy recente de verdade (RS e pods de 2 min)" 2 2 0
checar "recente com pods falhando" 'analise | grep -q "recente=1.*deploy_recente_com_pods_falhando"'

rodar "4. Deploy recente, mas os pods novos ficaram prontos" 2 2 2
checar "não faz rollback" 'analise | grep -q "pods_novos_prontos"'

rodar "5. Deploy recente sem revisão anterior para voltar" 2 2 0 sem_anterior
checar "não faz rollback" 'analise | grep -q "sem_revisao_anterior"'

rodar "6. Sem pods listados: cai para a data do ReplicaSet" 2 nenhum 0
checar "usa o ReplicaSet como base" 'analise | grep -q "recente=1.*base=replicaset"'

rodar "7. Aviso de início da queda" 2 2 0
checar "começa com Vigia:" 'grep -q "^Vigia: a aplicação não responde" "$T/fix/telegram.txt"'

echo; echo "resultado: $ok ok, $falhou com falha"; [ "$falhou" = 0 ]
