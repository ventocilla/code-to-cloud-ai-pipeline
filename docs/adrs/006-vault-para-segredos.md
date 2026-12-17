---
adr_number: "006"
status: obsoleto
created: 2026-12-17
supersedes: ""
superseded_by: "007"
---

# ADR 006: Vault no lugar dos Secrets do Kubernetes

## Contexto

A aplicação e o Job de migration precisam de `DATABASE_URL` e `SECRET_KEY`. A especificação previa um
Secret do Kubernetes, que guarda os valores apenas codificados em base64 e os expõe a quem puder ler
Secrets no namespace. O uso do Vault é requisito do projeto.

Verificado em 2026-12-17: a versão atual do Vault é a
[2.2.2](https://github.com/hashicorp/vault/releases), e o Helm chart
[0.35.0](https://github.com/hashicorp/vault-helm/blob/main/CHANGELOG.md) foi testado com Kubernetes 1.37.
A [página de suporte](https://developer.hashicorp.com/vault/docs/deploy/kubernetes/helm) ainda lista só
até a 1.36.

## Alternativas Consideradas

- **Secret do Kubernetes** — nada a instalar, mas não atende ao requisito.
- **Vault com o Vault Secrets Operator** — simples para a aplicação, porém
  [copia os valores para um Secret do Kubernetes](https://developer.hashicorp.com/vault/docs/deploy/kubernetes/vso).
- **Vault com o Agent Injector** — entrega os valores ao pod em um
  [volume em memória](https://developer.hashicorp.com/vault/docs/deploy/kubernetes/injector), sem criar
  Secret. Acrescenta um contêiner auxiliar à subida de cada pod.
- **Desbloqueio automático** — evita a ação manual após um reinício, mas exige um serviço de chaves
  externo. Com o KMS da AWS, a fase 1 dependeria da AWS.

## Decisão

As credenciais da aplicação ficam no Vault, que roda dentro do cluster com armazenamento persistente. O
Agent Injector as entrega à aplicação e ao Job de migration, que se autenticam com a própria conta de
serviço do Kubernetes. O desbloqueio é manual. Na fase 2, a AWS tem um Vault próprio, independente do da
DigitalOcean.

## Consequências

- **Positivas:** nenhuma credencial da aplicação em Secret do Kubernetes, na imagem ou no repositório;
  acesso controlado por política e por conta de serviço.
- **Negativas:** mais componentes para operar e mais memória no nó. Depois de um reinício, o Vault volta
  bloqueado e nenhum pod novo da aplicação sobe até alguém desbloqueá-lo.
- **Neutras / trade-offs aceitos:** as chaves de desbloqueio e o token inicial precisam ser guardados
  fora do cluster e do repositório; sem as chaves, perde-se o acesso ao conteúdo. A troca automática da
  senha do banco fica fora do escopo.
