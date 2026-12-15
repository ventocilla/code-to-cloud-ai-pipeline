---
adr_number: "001"
status: aceito
created: 2026-12-15
supersedes: ""
superseded_by: ""
---

# ADR 001: Exposição em HTTP pelo IP do Load Balancer, sem domínio

## Contexto

A aplicação roda em um cluster DOKS e precisa ser acessível pela internet. O projeto é didático e de
portfólio, com economia como restrição, e não haverá compra de domínio.

## Alternativas Consideradas

- **Domínio próprio com HTTPS e certificado automático** — tráfego criptografado e endereço amigável,
  padrão de produção. Exige comprar um domínio e operar mais componentes no cluster.
- **HTTP pelo IP do Load Balancer** — um único Service do tipo `LoadBalancer`, sem DNS nem certificado.
  O tráfego do usuário não é criptografado.

## Decisão

A aplicação é exposta por um Service do tipo `LoadBalancer`, em HTTP na porta 80, pelo IP público. Não
há domínio, Ingress nem TLS nesse trecho. Pesou a simplicidade em um projeto didático sem domínio.

## Consequências

- **Positivas:** um só recurso resolve a exposição; nenhuma dependência de DNS ou de certificado.
- **Negativas:** os dados trafegam sem criptografia entre o usuário e o Load Balancer, inclusive o
  token de edição, que dá permissão para alterar um evento.
- **Neutras / trade-offs aceitos:** tudo o que a aplicação serve na sua porta HTTP fica público; por
  isso `/metrics` não é exposto. Adotar domínio e HTTPS exige um ADR novo que substitua este.
