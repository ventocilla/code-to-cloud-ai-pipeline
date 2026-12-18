---
adr_number: "005"
status: obsoleto
created: 2026-12-15
supersedes: ""
superseded_by: "008"
---

# ADR 005: Terraform apenas na AWS; DigitalOcean por linha de comando

## Contexto

O projeto terá infraestrutura em duas nuvens, em fases. A DigitalOcean é criada uma vez e permanece. O
ambiente da AWS é criado e destruído sob demanda (ADR 004), e precisa ser recriado de forma repetível em
um momento de falha.

## Alternativas Consideradas

- **Terraform nas duas nuvens** — uma só forma de trabalhar, mas acrescenta complexidade à fase 1.
- **Linha de comando nas duas** — simples, mas recriar a AWS à mão durante uma falha é lento e sujeito a
  erro.
- **Terraform só na AWS** — automação onde recriar o ambiente é parte do requisito.

## Decisão

A infraestrutura da AWS é descrita em Terraform. A da DigitalOcean é criada por linha de comando e fica
fora do Terraform.

## Consequências

- **Positivas:** fase 1 simples; criação e destruição do ambiente AWS repetíveis.
- **Negativas:** duas formas de operar; a infraestrutura da DigitalOcean não fica versionada como código.
- **Neutras / trade-offs aceitos:** o estado do Terraform pode conter segredos e não vai para o
  repositório.
