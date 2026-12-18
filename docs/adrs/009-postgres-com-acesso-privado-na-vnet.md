---
adr_number: "009"
status: aceito
created: 2026-12-17
supersedes: "003"
superseded_by: ""
---

# ADR 009: Postgres sem acesso público, na VNet do cluster

## Contexto

Só a aplicação e o Job de migration, que rodam no cluster, se conectam ao banco. O ADR 003 resolvia isso
com recursos da DigitalOcean. Na Azure (ADR 008), o Flexible Server pode ser criado dentro de uma VNet.

## Alternativas Consideradas

- **Acesso público com regras de firewall** — mais simples, mas o banco fica exposto à internet e a regra
  precisa acompanhar o IP de saída do cluster.
- **Acesso privado por integração à VNet** — sem endereço público; exige uma subnet delegada e uma zona
  de DNS privado.

## Decisão

O banco usa acesso privado, em uma subnet delegada da mesma VNet do cluster, resolvido por uma zona de
DNS privado. A aplicação e o Job conectam com `sslmode=require`. A escolha do modo não pode ser trocada
depois de criado o servidor.

## Consequências

- **Positivas:** nenhum endereço público; nenhuma regra de firewall para manter.
- **Negativas:** administrar o banco só é possível de dentro da VNet.
- **Neutras / trade-offs aceitos:** `sslmode=require` criptografa, mas não valida o certificado do
  servidor.
