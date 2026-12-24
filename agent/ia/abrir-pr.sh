#!/usr/bin/env bash
# Faz a parte mecânica: cria a branch, reverte o merge candidato, envia e abre a PR (ADR 010).
# Uso: abrir-pr.sh REPO FATOS.json MODELO.json SAIDA_DIR
# Imprime, na última linha, PR_URL=<url> (vazio se não abriu). IA_DRY_RUN=1 não envia nem abre nada.
set -u
REPO="$1"; FATOS="$2"; MODELO="$3"; OUT="$4"
IA="$(cd "$(dirname "$0")" && pwd)"
SLUG="${REPO_SLUG:-ventocilla/code-to-cloud-ai-pipeline}"
mkdir -p "$OUT"

campo() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1]));
for k in sys.argv[2].split("."): d=(d or {}).get(k) if isinstance(d,dict) else None
print("" if d is None else d)' "$1" "$2"; }

sha=$(campo "$FATOS" repositorio.candidato.sha)
curto=$(campo "$FATOS" repositorio.candidato.curto)
pr_orig=$(campo "$FATOS" repositorio.candidato.pr)
assunto=$(campo "$FATOS" repositorio.candidato.assunto)
[ -n "$sha" ] || { echo "sem merge candidato" >&2; echo "PR_URL="; exit 3; }

# o corpo da PR vem de um modelo fixo: fatos exatos + os campos de texto do modelo
python3 - "$FATOS" "$MODELO" "$IA/corpo-pr.md.tpl" "$OUT/corpo-pr.md" <<'PY'
import json, sys
fatos, modelo, tpl, saida = sys.argv[1:5]
f = json.load(open(fatos)); m = json.load(open(modelo)); t = open(tpl).read()
c = f["repositorio"]["candidato"]; inc = f["incidente"]
acao, restab = inc.get("acao"), inc.get("restabelecida")
feito = ("O vigia fez o rollback no cluster (kubectl rollout undo) e a aplicação voltou." if acao == "rollback" and restab
         else "O vigia fez o rollback, mas a aplicação não voltou." if acao == "rollback"
         else "Nada foi alterado no cluster.")
vals = {
 "INICIO": f["inicio_legivel"],
 "ACAO": "rollback para a revisão anterior" if acao == "rollback" else "nenhuma alteração",
 "RESTABELECIDA": "sim" if restab else "não",
 "CAUSA": m["causa"], "CURTO": c["curto"],
 "PR_REF": f" (PR #{c['pr']})" if c.get("pr") else "",
 "DIFF": (c.get("diff") or "").replace("```", "'''"),
 "FEITO": feito, "GATES": m["por_que_gates_nao_pegaram"],
}
for k, v in vals.items():
    t = t.replace("{{" + k + "}}", str(v))
open(saida, "w").write(t)
PY

titulo="$assunto"
if [ -n "$pr_orig" ]; then
  t=$(gh pr view "$pr_orig" --repo "$SLUG" --json title -q .title 2>/dev/null); [ -n "$t" ] && titulo="$t"
fi
titulo=$(printf '%s' "$titulo" | sed -E 's/^(\[agente\] Reverte: )+//')
titulo="[agente] Reverte: $titulo"
branch="agente/reverte-${curto}-$(date -u +%H%M)"

if [ "${IA_DRY_RUN:-0}" = "1" ]; then
  echo "ENSAIO: branch=$branch" >&2; echo "ENSAIO: título=$titulo" >&2; echo "ENSAIO: corpo em $OUT/corpo-pr.md" >&2
  echo "PR_URL="; exit 0
fi

# idempotência: se já existe PR aberta de revert desse merge, devolve o link dela
existente=$(gh pr list --repo "$SLUG" --state open --json headRefName,url -q ".[]|select(.headRefName|startswith(\"agente/reverte-$curto\"))|.url" 2>/dev/null | head -1)
[ -n "$existente" ] && { echo "PR_URL=$existente"; exit 0; }

git -C "$REPO" switch -q -c "$branch" || { echo "não criou a branch" >&2; echo "PR_URL="; exit 4; }
if ! git -C "$REPO" revert -m 1 --no-edit "$sha" >/dev/null 2>&1; then
  git -C "$REPO" revert --abort >/dev/null 2>&1; echo "revert com conflito" >&2; echo "PR_URL="; exit 5
fi
git -C "$REPO" push -q -u origin HEAD || { echo "push falhou" >&2; echo "PR_URL="; exit 6; }
url=$(gh pr create --repo "$SLUG" --base main --head "$branch" --title "$titulo" --body-file "$OUT/corpo-pr.md" 2>/dev/null | grep -oE 'https://github.com/[^ ]+/pull/[0-9]+' | tail -1)
echo "PR_URL=${url}"
[ -n "$url" ] || exit 7
