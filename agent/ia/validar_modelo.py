#!/usr/bin/env python3
"""Valida a resposta do modelo: extrai o JSON, confere as chaves, limpa e limita o texto.

Uso: validar_modelo.py ARQUIVO_COM_A_RESPOSTA   ->  imprime o JSON limpo; sai com 1 se for inválido.
"""
import json
import re
import sys

LIMITES = {"resumo": 300, "causa": 450, "por_que_gates_nao_pegaram": 450}


def limpar(texto, n):
    texto = re.sub(r"[\x00-\x1f\x7f]", " ", str(texto))   # sem caracteres de controle nem quebras
    texto = re.sub(r"\s+", " ", texto).strip()
    return texto if len(texto) <= n else texto[: n - 3] + "..."


def main():
    bruto = open(sys.argv[1], errors="ignore").read()
    i, j = bruto.find("{"), bruto.rfind("}")
    if i < 0 or j <= i:
        sys.exit(1)
    try:
        dados = json.loads(bruto[i : j + 1])
    except Exception:
        sys.exit(1)
    saida = {}
    for chave, limite in LIMITES.items():
        valor = dados.get(chave)
        if not isinstance(valor, str) or not valor.strip():
            sys.exit(1)
        saida[chave] = limpar(valor, limite)
    print(json.dumps(saida, ensure_ascii=False))


if __name__ == "__main__":
    main()
