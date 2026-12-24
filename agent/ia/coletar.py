#!/usr/bin/env python3
"""Coleta os fatos do incidente, sem modelo e só com leitura (ADR 010).

Uso: coletar.py INCIDENTE.json REPO_DIR SAIDA.json
Variáveis: NS, DEPLOY, JANELA_H (idade máxima do merge candidato, em horas).
"""
import datetime as dt
import json
import os
import re
import subprocess
import sys

NS = os.environ.get("NS", "encontros-tech")
DEPLOY = os.environ.get("DEPLOY", "encontros-tech")
JANELA_H = int(os.environ.get("JANELA_H", "48"))
JANELA_EVENTOS_S = int(os.environ.get("JANELA_EVENTOS_S", "900"))  # eventos desde 15 min antes do incidente
# merges feitos pelo próprio agente (reverts) nunca são candidatos a serem revertidos de novo
REVERT_DO_AGENTE = re.compile(r"agente/reverte|\[agente\] Reverte|^Revert ", re.I)
KUBECTL = os.environ.get("KUBECTL", "kubectl")


def sh(args, cwd=None, limite=None):
    try:
        r = subprocess.run(args, cwd=cwd, capture_output=True, text=True, timeout=40)
        out = r.stdout if r.returncode == 0 else ""
    except Exception:
        out = ""
    return out[:limite] if limite else out


def kjson(*args):
    out = sh([KUBECTL, "-n", NS, *args, "-o", "json", "--request-timeout=15s"])
    try:
        return json.loads(out)
    except Exception:
        return {}


def na_janela(ts, corte):
    try:
        return dt.datetime.fromisoformat(ts.replace("Z", "+00:00")).timestamp() >= corte
    except Exception:
        return True  # sem data legível: mantém, melhor sobrar um aviso do que perder um


def idade_legivel(seg):
    m = max(int(seg // 60), 0)
    if m < 60:
        return f"{m} min"
    if m < 60 * 48:
        return f"{m // 60} h"
    return f"{m // 1440} dias"


def app_responde():
    """True/False se /health/ready responde 200; None se não der para saber."""
    url = os.environ.get("APP_URL")
    if not url:
        ip = sh([KUBECTL, "-n", NS, "get", "svc", DEPLOY, "-o", "jsonpath={.status.loadBalancer.ingress[0].ip}", "--request-timeout=10s"]).strip()
        if not ip:
            return None
        url = f"http://{ip}/health/ready"
    try:
        import urllib.request
        with urllib.request.urlopen(url, timeout=5) as r:
            return r.status == 200
    except Exception:
        return False


def cortar(texto, n):
    texto = re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f]", "", texto or "")
    return texto if len(texto) <= n else texto[: n - 3] + "..."


def main():
    inc_path, repo, saida = sys.argv[1:4]
    inc = json.load(open(inc_path))
    inicio = dt.datetime.fromtimestamp(inc.get("inicio", 0), dt.timezone.utc)

    # cluster (somente leitura)
    dep = kjson("get", "deploy", DEPLOY)
    spec = dep.get("spec", {})
    st = dep.get("status", {})
    deployment = {
        "imagem": (spec.get("template", {}).get("spec", {}).get("containers") or [{}])[0].get("image"),
        "estrategia": spec.get("strategy", {}).get("type"),
        "desejadas": spec.get("replicas"),
        "prontas": st.get("readyReplicas", 0),
    }
    replicasets = []
    for r in kjson("get", "rs", "-l", "app.kubernetes.io/name=encontros-tech").get("items", []):
        replicasets.append({
            "nome": r["metadata"]["name"],
            "revisao": r["metadata"].get("annotations", {}).get("deployment.kubernetes.io/revision"),
            "imagem": (r["spec"]["template"]["spec"]["containers"] or [{}])[0].get("image"),
            "replicas": r["spec"].get("replicas", 0),
            "prontas": r.get("status", {}).get("readyReplicas", 0),
            "criado": r["metadata"].get("creationTimestamp"),
        })
    pods = []
    for p in kjson("get", "pods").get("items", []):
        motivo = None
        for c in p.get("status", {}).get("containerStatuses", []) or []:
            w = (c.get("state") or {}).get("waiting")
            if w:
                motivo = w.get("reason")
        pods.append({"nome": p["metadata"]["name"], "fase": p.get("status", {}).get("phase"), "motivo": motivo})
    eventos = []
    itens = kjson("get", "events").get("items", [])
    itens.sort(key=lambda e: e.get("lastTimestamp") or e.get("eventTime") or "")
    corte = inicio.timestamp() - JANELA_EVENTOS_S  # só avisos desta janela, não os de antes do incidente
    for e in itens[-50:]:
        if e.get("type") == "Warning" and na_janela(e.get("lastTimestamp") or e.get("eventTime"), corte):
            eventos.append({"motivo": e.get("reason"), "mensagem": cortar(e.get("message"), 200)})
    eventos = eventos[-15:]

    # repositório: merge mais recente que mexeu em k8s/ dentro da janela
    candidato = None
    log = sh(["git", "log", "--first-parent", "--merges", "-n", "10", "--format=%H%x09%ct%x09%s", "--", "k8s/"], cwd=repo)
    agora = dt.datetime.now(dt.timezone.utc).timestamp()
    for linha in log.splitlines():
        sha, ct, assunto = (linha.split("\t") + ["", ""])[:3]
        if REVERT_DO_AGENTE.search(assunto):
            continue
        if sha and ct.isdigit() and agora - int(ct) <= JANELA_H * 3600:
            m = re.search(r"#(\d+)", assunto)
            candidato = {
                "sha": sha, "curto": sha[:8], "assunto": cortar(assunto, 200),
                "data": dt.datetime.fromtimestamp(int(ct), dt.timezone.utc).strftime("%d/%m/%Y %H:%M:%S UTC"),
                "idade": idade_legivel(agora - int(ct)),
                "pr": int(m.group(1)) if m else None,
                "diff": cortar(sh(["git", "diff", f"{sha}^1", sha, "--", "k8s/"], cwd=repo), 5000),
            }
            break

    # gates reais do projeto
    gates = []
    for linha in open(os.path.join(repo, "docs/pipeline.md"), errors="ignore") if os.path.exists(os.path.join(repo, "docs/pipeline.md")) else []:
        if linha.startswith("| GATE-"):
            gates.append(cortar(linha.strip(), 400))
    script = os.path.join(repo, ".github/scripts/gates-versao.sh")
    if os.path.exists(script):
        for linha in open(script, errors="ignore"):
            if "grep -rhoE" in linha or "image:" in linha:
                gates.append("gates-versao.sh: " + cortar(linha.strip(), 200))

    fatos = {
        "incidente": inc,
        "inicio_legivel": inicio.strftime("%d/%m/%Y %H:%M:%S UTC"),
        "cluster": {"deployment": deployment, "replicasets": replicasets, "pods": pods, "eventos_de_aviso": eventos, "app_responde": app_responde()},
        "repositorio": {"candidato": candidato},
        "gates": gates,
    }
    json.dump(fatos, open(saida, "w"), ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
