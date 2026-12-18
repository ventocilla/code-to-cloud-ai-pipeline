---
adr_number: "008"
status: aceito
created: 2026-12-17
supersedes: "005"
superseded_by: ""
---

# ADR 008: Azure como ambiente principal, criado pelo Azure CLI

## Contexto

A fase 1 foi especificada para a DigitalOcean (ADR 005), mas nada chegou a ser criado. O responsável pelo
projeto decidiu usar a Azure, onde tem uma assinatura Free Trial com crédito. A economia continua sendo
restrição, o usuário do projeto está em Portugal e o ambiente fica desligado quando não está em uso.

## Alternativas Consideradas

- **DigitalOcean** — menor custo de tabela (cerca de US$ 39/mês na menor configuração), pago do bolso e
  sem como pausar os recursos sem apagá-los.
- **Azure** — custo de tabela maior (cerca de US$ 79/mês), coberto pelo crédito, com cluster e banco que
  podem ser parados.

## Decisão

A fase 1 roda na Azure, região `swedencentral`, com AKS (camada Free, 1 nó) e Azure Database for
PostgreSQL Flexible Server. A infraestrutura é criada pelo Azure CLI. Terraform continua apenas na AWS.
`eastus` foi descartada porque a assinatura não pode criar Postgres nela.

Nos ADRs 001, 004 e 006, onde se lê DigitalOcean ou DOKS, vale Azure ou AKS. As decisões deles não mudam.

## Consequências

- **Positivas:** sem gasto do bolso enquanto houver crédito; o ambiente pode ser parado.
- **Negativas:** o crédito do Free Trial tem prazo; a cota é de 4 vCPUs; parado, ainda há cobrança de
  discos e, possivelmente, de Load Balancer e IPs.
- **Neutras / trade-offs aceitos:** o banco parado é religado pela Azure após 7 dias.
