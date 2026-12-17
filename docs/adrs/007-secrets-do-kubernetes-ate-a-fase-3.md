---
adr_number: "007"
status: aceito
created: 2026-12-17
supersedes: "006"
superseded_by: ""
---

# ADR 007: Secrets do Kubernetes nas fases 1 e 2, Vault na fase 3

## Contexto

O [ADR 006](006-vault-para-segredos.md) previa o Vault desde a fase 1. O projeto acompanha uma série de
aulas que usa Secrets do Kubernetes, e o Vault acrescentaria instalação com Helm, desbloqueio manual e
um contêiner auxiliar em cada pod antes mesmo do primeiro deploy. O projeto é didático.

## Alternativas Consideradas

- **Vault desde a fase 1** — evita credenciais em Secret desde o início, mas atrasa o primeiro deploy e
  afasta o projeto do material que está sendo seguido.
- **Secrets do Kubernetes em definitivo** — mais simples, mas abre mão do Vault, que é requisito.
- **Secrets primeiro, Vault depois da AWS** — primeiro deploy simples e troca posterior com a aplicação já
  funcionando nas duas nuvens.

## Decisão

Nas fases 1 e 2, `DATABASE_URL` e `SECRET_KEY` ficam em um Secret do Kubernetes, criado por linha de
comando e fora do repositório. Na fase 3, depois da AWS, o Vault substitui esse Secret. O desenho da fase
3 é o do ADR 006: Vault no cluster, entrega pelo Agent Injector, desbloqueio manual e um Vault por nuvem.

## Consequências

- **Positivas:** menos componentes e menos memória no primeiro deploy; a troca para o Vault fica
  registrada como uma evolução do projeto.
- **Negativas:** até a fase 3, as credenciais ficam apenas codificadas em base64 no Secret, legíveis por
  quem puder ler Secrets no namespace. Em produção, o Vault ou equivalente viria desde o início.
- **Neutras / trade-offs aceitos:** a fase 3 altera os manifestos da aplicação e do Job. O Secret antigo
  precisa ser apagado e as credenciais trocadas, porque já terão passado por ele.
