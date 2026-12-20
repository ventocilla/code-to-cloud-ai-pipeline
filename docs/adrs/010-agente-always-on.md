---
adr_number: "010"
status: aceito
created: 2026-12-20
supersedes: ""
superseded_by: ""
---

# ADR 010: Agente always-on para restabelecer a aplicação após um deploy com falha

> **Situação em 2026-12-20:** decidido e ainda não implementado.

## Contexto

A pipeline entrega sem aprovação manual, e um deploy com falha pode tirar a aplicação do ar até alguém
perceber e corrigir. O objetivo é reduzir o tempo de restabelecimento, com o responsável avisado. A
demonstração de Fabricio Veronez, que usa o Hermes pelo Slack, é a referência.

Com `maxUnavailable: 0`, uma imagem inválida sozinha não derruba a aplicação: os pods antigos continuam
no ar. O teste da demonstração troca também a estratégia do Deployment para `Recreate`.

## Alternativas Consideradas

**Ferramenta do agente**

- **Claude Duet** — versão preliminar, verifica os serviços a cada poucas horas.
- **Hermes numa VM própria** — reage em minutos e permite definir os acessos; exige manter a VM ligada.

**Fluxo de correção**

- **Aprovar antes do rollback** — mantém o controle, mas a volta depende de alguém responder.
- **Corrigir só por proposta de mudança** — sem acesso de escrita ao cluster, mas mais lenta.
- **Rollback imediato, com aviso, e proposta de mudança depois** — volta mais rápida; o cluster muda sem
  aprovação.

**Detecção**

- **Script que testa a aplicação por HTTP** — simples, e vê de fora do cluster, como o usuário.
- **Prometheus** — explica a causa e guarda histórico, mas não detecta a queda total mais rápido e pede
  mais recursos num cluster de um nó.

## Decisão

- O **Hermes** roda numa VM Linux na Azure (`swedencentral`), sempre ligada, e conversa pelo **Telegram**
  com um único usuário autorizado. O modelo vem da **API da OpenAI**.
- Um script na VM testa `/health/ready` a cada minuto. **Duas falhas seguidas** contam como queda, e o
  aviso sai antes de qualquer ação.
- Se houve **deploy recente e os pods novos falham**, o script faz `kubectl rollout undo` uma única vez,
  sem esperar aprovação nem o modelo, e testa de novo.
- **Outra causa** (banco, rede, ConfigMap, Secret, Service) ou **deploy que mudou o esquema do banco**: o
  agente diagnostica, propõe e espera a aprovação no Telegram.
- Se o rollback não resolver, o agente para e pede ajuda.
- Depois da volta, o agente abre a proposta de mudança que reverte o código, como exige o rollback em
  [`pipeline.md`](../pipeline.md). O merge é do responsável.
- Acessos mínimos: ServiceAccount restrito ao namespace `encontros-tech`; identidade da VM só para ler e
  ligar o banco e o cluster; token do GitHub só deste repositório.
- **Prometheus e Grafana** ficam para uma segunda etapa, para diagnóstico e histórico.

## Consequências

- **Positivas:** a aplicação volta sem depender de alguém estar disponível; fica registro do que aconteceu.
- **Negativas:** o agente altera o cluster sem aprovação; a VM, o cluster e o banco consomem crédito
  ligados, e o modelo é pago à parte.
- **Neutras / trade-offs aceitos:** até o merge, a `main` diverge do cluster, e um novo deploy pode
  repetir a falha. Se o nó ou o banco caírem, o agente só avisa e propõe.

## A confirmar na implementação

- O aviso sai antes do rollback, e o script não para num pedido de confirmação do Hermes.
- O token do GitHub do agente não consegue fazer merge na `main`.
- O que conta como deploy recente (proposta: 15 minutos).
