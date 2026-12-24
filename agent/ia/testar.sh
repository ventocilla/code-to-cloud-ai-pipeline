#!/usr/bin/env bash
# Teste local do agente de IA, sem cluster, GitHub, Telegram nem modelo reais (ADR 010).
# Usa um repositório Git de mentira (com merge, revert e push) e simulações no PATH.
set -u
AQUI="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"; trap 'kill $SRV 2>/dev/null; rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/fix" "$T/home/.hermes"
G="git -c user.name=t -c user.email=t@t"
ok=0; falhou=0
checar() { if eval "$2"; then echo "  ok: $1"; ok=$((ok+1)); else echo "  FALHOU: $1"; falhou=$((falhou+1)); fi; }

# --- repositório de mentira: origin + clone do agente, com um merge que mexeu em k8s/
git init -q --bare "$T/origin.git"
git clone -q "$T/origin.git" "$T/semente" 2>/dev/null
( cd "$T/semente" && git checkout -q -b main && mkdir -p k8s docs .github/scripts \
  && printf 'spec:\n  strategy:\n    type: RollingUpdate\n  image: vento123/evento-encontros-tech:0.3.0\n' > k8s/30-deployment.yaml \
  && printf '| GATE-005 | merge e publicar | A versão nos manifestos é igual à do projeto | Idem | Nenhum |\n' > docs/pipeline.md \
  && printf 'grep -rhoE "image: ${IMAGEM}:[^[:space:]]+" k8s\n' > .github/scripts/gates-versao.sh \
  && $G add -A && $G commit -qm base && git push -q origin main \
  && git checkout -q -b teste/x && printf 'spec:\n  strategy:\n    type: Recreate\n  image: vento123/evento-encontrostech:0.3.0\n' > k8s/30-deployment.yaml \
  && $G commit -qam "muda" && git checkout -q main && $G merge -q --no-ff teste/x -m "Merge pull request #13 from fulano/teste/x" \
  && git checkout -q -b agente/reverte-abc12345-1111 && printf 'a: b\n' > k8s/99-outro.yaml && $G add -A && $G commit -qm "reverte" \
  && git checkout -q main && $G merge -q --no-ff agente/reverte-abc12345-1111 -m "Merge pull request #15 from fulano/agente/reverte-abc12345-1111" \
  && git push -q origin main ) 
git clone -q "$T/origin.git" "$T/repo" 2>/dev/null
git -C "$T/origin.git" symbolic-ref HEAD refs/heads/main

# --- simulações
cat > "$T/bin/kubectl" <<'K'
#!/usr/bin/env bash
case "$*" in
 *"get deploy"*) echo '{"spec":{"replicas":2,"strategy":{"type":"Recreate"},"template":{"spec":{"containers":[{"image":"vento123/evento-encontros-tech:0.3.0"}]}}},"status":{"readyReplicas":2}}';;
 *"get rs"*) echo '{"items":[{"metadata":{"name":"a","annotations":{"deployment.kubernetes.io/revision":"4"},"creationTimestamp":"2026-12-23T10:00:00Z"},"spec":{"replicas":2,"template":{"spec":{"containers":[{"image":"x:1"}]}}},"status":{"readyReplicas":2}}]}';;
 *"get pods"*) echo '{"items":[{"metadata":{"name":"p1"},"status":{"phase":"Running","containerStatuses":[{"state":{"running":{}}}]}}]}';;
 *"get events"*) echo '{"items":[{"type":"Warning","reason":"Antigo","message":"de antes do incidente","lastTimestamp":"2026-12-23T14:46:00Z"},{"type":"Warning","reason":"Failed","message":"ErrImagePull","lastTimestamp":"'"$(date -u +%Y-%m-%dT%H:%M:%SZ)"'"}]}';;
esac
K
cat > "$T/bin/gh" <<'K'
#!/usr/bin/env bash
case "$*" in
 "api user -q .id") echo 42;; "api user -q .login") echo fulano;;
 "pr view"*) echo "Teste: deploy problemático";;
 "pr list"*) ;;
 "pr create"*) while [ $# -gt 0 ]; do [ "$1" = "--body-file" ] && cp "$2" "$FIX/pr_body.md"; shift; done; echo "https://github.com/x/y/pull/99";;
esac
K
cat > "$T/bin/hermes" <<'K'
#!/usr/bin/env bash
case "$MOCK" in
 ok) echo "ruído"; echo '```json'; echo '{"resumo":"Imagem com nome errado e Recreate derrubaram a app.","causa":"A estratégia passou de RollingUpdate para Recreate e a imagem perdeu o hífen.","por_que_gates_nao_pegaram":"O GATE-005 só confere linhas com o nome oficial da imagem."}'; echo '```';;
 longo) printf '{"resumo":"linha1\\nlinha2 %s","causa":"c","por_que_gates_nao_pegaram":"g"}' "$(head -c 900 /dev/zero | tr '\0' 'a')";;
 *) echo "texto sem json"; exit 3;;
esac
K
cat > "$T/bin/curl" <<'K'
#!/usr/bin/env bash
cat >/dev/null; for x in "$@"; do [[ $x == text=* ]] && printf '%s\n---\n' "${x#text=}" >> "$FIX/telegram.txt"; done
K
chmod +x "$T/bin/"*
# servidor de mentira para a API direta
PORT=$((20000 + RANDOM % 20000))
python3 - "$PORT" <<'PY' &
import http.server, json, sys
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length", 0)))
        c = json.dumps({"resumo": "Resumo vindo da API direta.", "causa": "Causa da API.", "por_que_gates_nao_pegaram": "Gates da API."})
        b = json.dumps({"choices": [{"message": {"content": c}}]}).encode()
        self.send_response(200); self.send_header("Content-Type", "application/json"); self.end_headers(); self.wfile.write(b)
    def log_message(self, *a): pass
http.server.HTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
PY
SRV=$!; sleep 1
printf 'TELEGRAM_BOT_TOKEN=tok\nTELEGRAM_ALLOWED_USERS=123\nOPENAI_API_KEY=k\n' > "$T/home/.hermes/.env"
inc() { echo "{\"inicio\":$(( $(date +%s) - 120 )),\"acao\":\"$1\",\"analise\":\"x\",\"restabelecida\":true}" > "$T/inc.json"; }

rodar() {  # nome, MOCK, IA_MODO, acao, extras...
  local nome="$1"; shift; local mock="$1"; local modo="$2"; local acao="$3"; shift 3
  echo "== $nome"
  rm -f "$T/fix/telegram.txt" "$T/fix/pr_body.md"
  git -C "$T/origin.git" for-each-ref --format='%(refname)' 'refs/heads/agente/*' | xargs -r -n1 git -C "$T/origin.git" update-ref -d
  inc "$acao"
  env PATH="$T/bin:$PATH" FIX="$T/fix" MOCK="$mock" IA_MODO="$modo" HOME="$T/home" HERMES="$T/bin/hermes" \
      INCIDENTE="$T/inc.json" HERMES_ENV="$T/home/.hermes/.env" REPO_DIR="$T/repo" KUBECTL="$T/bin/kubectl" \
      OPENAI_BASE_URL="http://127.0.0.1:$PORT" "$@" bash "$AQUI/ia.sh" > "$T/saida.log" 2>&1
}
branches() { git -C "$T/origin.git" for-each-ref --format='%(refname)' 'refs/heads/agente/*' | wc -l; }
URG_PR="necessita merge urgente"; URG_TG="Ação (você): necessita merge urgente"

rodar "1. Hermes devolve JSON (com ruído e bloco de código) -> PR" ok hermes rollback
checar "abriu uma branch agente/ no remoto" '[ "$(branches)" = 1 ]'
checar "a PR traz a linha de merge urgente" 'grep -q "$URG_PR" "$T/fix/pr_body.md"'
checar "a PR traz o diff real da mudança" 'grep -q "^+.*Recreate" "$T/fix/pr_body.md"'
checar "o candidato é o #13, não o revert do próprio agente (#15)" 'grep -q "PR #13" "$T/fix/pr_body.md" && ! grep -q "PR #15" "$T/fix/pr_body.md"'
checar "a PR usa a causa do modelo" 'grep -q "perdeu o hífen" "$T/fix/pr_body.md"'
checar "a PR não tem \\n literal" '! grep -q "\\\\n" "$T/fix/pr_body.md"'
checar "o Telegram recebe o link e a urgência" 'grep -q "pull/99" "$T/fix/telegram.txt" && grep -q "$URG_TG" "$T/fix/telegram.txt"'
checar "o revert desfez a mudança no remoto" 'git -C "$T/origin.git" show "$(git -C "$T/origin.git" for-each-ref --format="%(refname)" "refs/heads/agente/*")":k8s/30-deployment.yaml | grep -q RollingUpdate'

rodar "2. Hermes falha -> cai para a API direta -> PR" falha hermes rollback
checar "abriu a PR com o texto da API" 'grep -q "Causa da API" "$T/fix/pr_body.md"'

rodar "3. Hermes e API falham -> texto padrão -> PR mesmo assim" falha hermes rollback "OPENAI_BASE_URL=http://127.0.0.1:1"
checar "abriu a PR com 'não verificado'" 'grep -q "não verificado" "$T/fix/pr_body.md"'

rodar "4. Resposta com quebra de linha e texto longo é limpa" longo hermes rollback
checar "o resumo no Telegram não tem quebra de linha e tem limite" '[ "$(grep -m1 "^Diagnóstico" "$T/fix/telegram.txt" | wc -c)" -lt 340 ]'

rodar "5. Sem rollback (acao=nenhuma) -> sem PR" ok hermes nenhuma
checar "não abriu branch" '[ "$(branches)" = 0 ]'
checar "avisa que não abriu PR, com o autor claro" 'grep -q "^Agente: não abri PR" "$T/fix/telegram.txt" && grep -q "^Ação (você):" "$T/fix/telegram.txt"'

rodar "6. Sem merge recente em k8s/ -> sem PR" ok hermes rollback JANELA_H=0
checar "não abriu branch" '[ "$(branches)" = 0 ]'
checar "explica o motivo" 'grep -q "não achei merge recente" "$T/fix/telegram.txt"'

rodar "7. Ensaio (IA_DRY_RUN=1) -> nada é enviado" ok hermes rollback IA_DRY_RUN=1
checar "não abriu branch" '[ "$(branches)" = 0 ]'
checar "mensagens com o prefixo [ENSAIO]" 'grep -q "^\[ENSAIO\]" "$T/fix/telegram.txt"'
checar "mostra o corpo da PR" 'grep -q "corpo da PR (ensaio)" "$T/saida.log"'
checar "o título não repete o prefixo do agente" '! grep -q "Reverte: \[agente\] Reverte" "$T/saida.log"'

echo "== 8. Fatos: só eventos da janela do incidente"
echo "{\"inicio\":$(( $(date +%s) - 120 )),\"acao\":\"rollback\"}" > "$T/inc8.json"
env PATH="$T/bin:$PATH" KUBECTL="$T/bin/kubectl" python3 "$AQUI/ia/coletar.py" "$T/inc8.json" "$T/repo" "$T/fatos8.json" > /dev/null 2>&1
checar "mantém o aviso recente" 'python3 -c "import json,sys; e=json.load(open(sys.argv[1]))[\"cluster\"][\"eventos_de_aviso\"]; sys.exit(0 if any(x[\"motivo\"]==\"Failed\" for x in e) else 1)" "$T/fatos8.json"'
checar "descarta o aviso de antes do incidente" 'python3 -c "import json,sys; e=json.load(open(sys.argv[1]))[\"cluster\"][\"eventos_de_aviso\"]; sys.exit(1 if any(x[\"motivo\"]==\"Antigo\" for x in e) else 0)" "$T/fatos8.json"'

rodar "9. Sem rollback, com merge suspeito e aplicação fora do ar -> aviso claro, sem PR" ok hermes nenhuma "APP_URL=http://127.0.0.1:$PORT/health/ready"
checar "não abriu branch" '[ "$(branches)" = 0 ]'
checar "cita o merge suspeito" 'grep -q "é o #13, de .* atrás, e pode ser a causa" "$T/fix/telegram.txt"'
checar "diz que a aplicação continua fora do ar" 'grep -q "^A aplicação continua fora do ar" "$T/fix/telegram.txt"'
checar "diz quem age e o que fazer" 'grep -q "^Ação (você): necessita intervenção urgente. Confira o merge #13" "$T/fix/telegram.txt"'
checar "não sobrou 'decisão sua'" '! grep -qi "decisão sua" "$T/fix/telegram.txt"'

rodar "10. Sem rollback e sem merge suspeito -> aviso claro, sem PR" ok hermes nenhuma JANELA_H=0 "APP_URL=http://127.0.0.1:$PORT/health/ready"
checar "diz que a causa não parece ser deploy" 'grep -q "A causa não parece ser um deploy recente" "$T/fix/telegram.txt"'
checar "diz quem age" 'grep -q "^Ação (você): necessita intervenção urgente" "$T/fix/telegram.txt"'

echo; echo "resultado: $ok ok, $falhou com falha"; [ "$falhou" = 0 ]
