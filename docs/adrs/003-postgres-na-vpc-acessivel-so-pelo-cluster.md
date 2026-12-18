---
adr_number: "003"
status: obsoleto
created: 2026-12-15
supersedes: ""
superseded_by: "009"
---

# ADR 003: Postgres na VPC do cluster, acessível só pelo cluster

## Contexto

Só a aplicação, que roda no cluster, se conecta ao banco; o navegador do usuário fala apenas com a
aplicação. O banco não pode ser acessado publicamente. A conexão é definida por uma única variável,
`DATABASE_URL`, usada pela aplicação e pelas migrations.

Fatos verificados na documentação da DigitalOcean em 2026-12-15:

- o endereço privado do banco só funciona a partir da mesma VPC
  ([conexão](https://docs.digitalocean.com/products/databases/postgresql/how-to/connect/));
- um cluster Kubernetes pode ser cadastrado como trusted source, e TLS é exigido em todas as conexões
  ([segurança](https://docs.digitalocean.com/products/databases/postgresql/how-to/secure/)).

## Alternativas Consideradas

- **Banco fora da VPC do cluster, com acesso público** — facilita administrar de fora, mas expõe o
  banco à internet e contraria o requisito.
- **Banco na mesma VPC, liberado só para o cluster** — tráfego pela rede privada e um único consumidor
  autorizado.

## Decisão

O Postgres gerenciado fica na mesma VPC dedicada do cluster. A aplicação e o Job de migration conectam
pelo endereço privado, com `sslmode=require`. A única trusted source é o cluster DOKS. Nenhum IP
externo é liberado.

## Consequências

- **Positivas:** banco fora do alcance dos usuários; nenhuma mudança de código, só a `DATABASE_URL`.
- **Negativas:** administrar o banco de fora do cluster exige uma liberação temporária. O endereço
  público continua existindo, protegido apenas pela trusted source.
- **Neutras / trade-offs aceitos:** `sslmode=require` criptografa, mas não valida o certificado do
  servidor; a DigitalOcean recomenda `verify-full`, que exigiria distribuir o certificado da CA. A
  documentação não diz se a regra do cluster cobre os IPs dos pods: testar no primeiro deploy e, se
  não cobrir, liberar também a faixa de rede dos pods, o que mantém esta decisão.
