---
adr_number: "004"
status: aceito
created: 2026-12-15
supersedes: ""
superseded_by: ""
---

# ADR 004: Redundância na AWS criada sob demanda, a partir de cópia diária do banco

> **Nota de 2026-12-19:** a fase 1 passou da DigitalOcean para a Azure ([ADR 008](008-azure-como-ambiente-principal.md)), e o ADR 003, citado abaixo, foi substituído pelo [ADR 009](009-postgres-com-acesso-privado-na-vnet.md). Onde este texto diz DigitalOcean, leia Azure. A decisão de manter a redundância na AWS, sob demanda, continua valendo. O texto original abaixo não foi alterado.

## Contexto

Na fase 2, o projeto precisa de redundância em outro provedor, a AWS, caso a DigitalOcean fique
indisponível. O projeto é didático, tem economia como restrição e não tem domínio, então não há como
redirecionar os usuários automaticamente. A aplicação não guarda estado; a dificuldade está no banco,
que aceita conexões só do cluster (ADR 003).

## Alternativas Consideradas

- **Sob demanda** — o ambiente só existe quando necessário e o banco é restaurado de uma cópia. Custo
  baixo; a volta é mais lenta e perde os dados posteriores à última cópia.
- **Em espera** — ambiente sempre ligado, com replicação contínua do banco. Volta mais rápida e pouca
  perda, mas custo fixo alto e a necessidade de abrir um caminho entre as nuvens até o banco.
- **Ativo nas duas nuvens** — quase sem interrupção, mas exige resolver escrita em dois bancos.

## Decisão

O ambiente na AWS é criado **sob demanda**, com EKS e RDS for PostgreSQL, equivalentes aos serviços da
fase 1. Uma cópia diária do banco fica guardada na AWS, fora da DigitalOcean. Pesou a coerência com um
ambiente principal de nó único e com a economia.

## Consequências

- **Positivas:** sem custo de cluster e banco parados; mesma imagem, migrations e manifestos base nas
  duas nuvens; o ADR 003 continua valendo, porque a cópia parte de dentro do cluster.
- **Negativas:** podem ser perdidos os dados de até um dia, ou mais se a última cópia tiver falhado. A
  ativação é manual e o endereço muda, e os usuários precisam ser avisados.
- **Neutras / trade-offs aceitos:** a redundância só é confiável se a restauração for testada. A volta
  para a DigitalOcean exige levar de volta os dados gravados na AWS.
