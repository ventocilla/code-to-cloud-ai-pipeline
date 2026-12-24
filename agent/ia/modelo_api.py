#!/usr/bin/env python3
"""Plano B: chama o modelo como uma função de texto, sem agente nem ferramentas.

Uso: modelo_api.py ARQUIVO_DO_PEDIDO  ->  imprime a resposta do modelo.
Chave: OPENAI_API_KEY no ambiente ou no arquivo HERMES_ENV (padrão ~/.hermes/.env). Nunca é impressa.
"""
import json
import os
import sys
import urllib.request


def chave():
    k = os.environ.get("OPENAI_API_KEY")
    if k:
        return k
    caminho = os.environ.get("HERMES_ENV", os.path.expanduser("~/.hermes/.env"))
    for linha in open(caminho, errors="ignore"):
        if linha.startswith("OPENAI_API_KEY="):
            return linha.split("=", 1)[1].strip().strip("\"'")
    sys.exit("sem chave da OpenAI")


def main():
    pedido = open(sys.argv[1], errors="ignore").read()
    base = os.environ.get("OPENAI_BASE_URL", "https://api.openai.com/v1")
    corpo = {
        "model": os.environ.get("IA_MODELO", "gpt-4.1-mini"),
        "temperature": 0,
        "response_format": {"type": "json_object"},
        "messages": [{"role": "user", "content": pedido}],
    }
    req = urllib.request.Request(
        base + "/chat/completions",
        data=json.dumps(corpo).encode(),
        headers={"Content-Type": "application/json", "Authorization": "Bearer " + chave()},
    )
    with urllib.request.urlopen(req, timeout=120) as r:
        print(json.load(r)["choices"][0]["message"]["content"])


if __name__ == "__main__":
    main()
