---
adr_number: "002"
status: aceito
created: 2026-12-15
supersedes: ""
superseded_by: ""
---

# ADR 002: Migrations com Alembic em um Job antes de cada deploy

## Contexto

A aplicação criava as tabelas ao subir (`create_all`). Isso não altera tabelas existentes, impedia a
aplicação de subir com o banco indisponível e se repetia em cada processo de cada réplica, com risco
de conflito na criação das tabelas.

## Alternativas Consideradas

- **Aplicação cria as tabelas ao subir** — nenhuma ferramenta nova, mas mantém os três problemas acima.
- **Alembic em um Job antes do deploy** — schema versionado e aplicado uma única vez por versão.
  Acrescenta uma dependência e um passo ao deploy.

## Decisão

O schema é versionado com Alembic 1.20.1 (Verificado no PyPI em 2026-12-15) e aplicado por um Job do
Kubernetes, com `alembic upgrade head`, antes de atualizar a aplicação. O Job usa a mesma imagem e a
mesma configuração. A aplicação não cria nem altera tabelas.

## Consequências

- **Positivas:** o schema evolui de forma rastreável; não há disputa entre réplicas; a aplicação sobe
  mesmo com o banco indisponível.
- **Negativas:** o deploy passa a ter uma ordem obrigatória: se o Job falhar, a aplicação não deve ser
  atualizada.
- **Neutras / trade-offs aceitos:** durante a atualização, a versão antiga da aplicação ainda roda
  sobre o schema novo; as migrations precisam ser compatíveis com as duas. A imagem precisa incluir
  `alembic.ini` e `src/migrations/`.
