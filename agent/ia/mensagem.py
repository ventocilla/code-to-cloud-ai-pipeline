#!/usr/bin/env python3
"""Monta o aviso final do Telegram quando o agente NÃO abriu PR (ADR 010).

Cada linha diz quem fala ou age: Agente (investiga e abre PR) ou Você (decide e faz o merge).
Uso: mensagem.py FATOS.json INCIDENTE.json MODELO.json
"""
import json
import sys

fatos, inc, modelo = (json.load(open(p)) for p in sys.argv[1:4])
resumo = " ".join(str(modelo.get("resumo", "")).split())
cand = (fatos.get("repositorio") or {}).get("candidato")
app = (fatos.get("cluster") or {}).get("app_responde")  # True, False ou None (não deu para saber)
rollback = inc.get("acao") == "rollback"

linhas = [f"Agente: diagnóstico: {resumo}"]
if cand:
    ref = f"#{cand['pr']}" if cand.get("pr") else f"`{cand['curto']}`"
    linhas.append(f"Agente: não abri PR. O merge mais recente em k8s/ é o {ref}, de {cand.get('idade', 'pouco')} atrás, e pode ser a causa.")
elif rollback:
    linhas.append("Agente: não abri PR: não achei merge recente em k8s/ para reverter.")
else:
    linhas.append("Agente: não abri PR, porque não há merge recente em k8s/.")

if app is False:
    linhas.append("A aplicação continua fora do ar.")
elif app is True:
    linhas.append("A aplicação voltou a responder.")

if rollback and not cand:
    acao = "necessita atenção: a aplicação voltou por rollback, mas não achei o merge a reverter. A main pode estar com a mudança errada."
elif cand and app is True:
    acao = f"confira o merge {ref} antes do próximo deploy; a aplicação já voltou."
elif cand:
    acao = f"necessita intervenção urgente. Confira o merge {ref}: se for a causa, faça o rollback e reverta o merge."
elif app is True:
    acao = "confira a causa; a aplicação já voltou."
else:
    acao = "necessita intervenção urgente. A causa não parece ser um deploy recente (ex.: banco ou cluster)."
linhas.append(f"Ação (você): {acao}")
print("\n".join(linhas))
