---
adr_number: "010"
status: aceito
created: 2026-12-20
supersedes: ""
superseded_by: ""
---

# ADR 010: Agente always-on para restabelecer a aplicação após um deploy com falha

> **Situação em 2026-12-24:** vigilância, rollback e proposta de correção implementados e testados numa rodada
> real (resultado em Consequências). Gatilho por issue, Prometheus e a aprovação pelo Telegram para outras
> causas continuam sem implementação.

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

**Gatilho por issue do GitHub**

- **Webhook do GitHub** — resposta imediata, mas exige abrir uma porta na VM e guardar uma chave de assinatura.
- **Consulta periódica com o `gh`** — um pouco mais lenta, sem porta aberta: só conexões de saída.

**Detecção**

- **Script que testa a aplicação por HTTP** — simples, e vê de fora do cluster, como o usuário.
- **Prometheus** — explica a causa e guarda histórico, mas não detecta a queda total mais rápido e pede
  mais recursos num cluster de um nó.

## Decisão

- O **Hermes** roda numa VM Linux na Azure (`swedencentral`), sempre ligada, e conversa pelo **Telegram**
  com um único usuário autorizado. O modelo vem da **API da OpenAI**.
- Um script (`watch.sh`), disparado por um timer do `systemd` a cada 30 s, testa `/health/ready`. **Duas falhas
  seguidas** contam como queda, e o aviso sai antes de qualquer ação.
- Se houve **deploy recente e os pods novos falham**, o script faz `kubectl rollout undo` uma única vez,
  sem esperar aprovação nem o modelo, e testa de novo. **Deploy recente** é o de até 15 minutos, medido pela idade
  do pod mais antigo da revisão atual, e não pela criação do ReplicaSet: o Kubernetes reaproveita um ReplicaSet
  antigo quando o template volta a ser igual a um já usado.
- **Outra causa** (banco, rede, ConfigMap, Secret, Service): o script só avisa e não altera nada. O agente
  diagnostica e, se houver um merge suspeito em `k8s/`, cita-o na mensagem; a ação é do responsável ("Ação
  (você): necessita intervenção urgente"). A detecção de deploy que mudou o esquema do banco não foi implementada.
- Se o rollback não resolver, o agente para e pede ajuda.
- Depois da volta, o agente abre a proposta de mudança que reverte o código, como exige o rollback em
  [`pipeline.md`](../pipeline.md). O merge é do responsável. **O script faz as ações e o modelo só raciocina:** o
  script coleta os fatos (cluster só leitura, merge mais recente em `k8s/` nas últimas 48 h, ignorando os
  reverts do próprio agente), o modelo devolve apenas um JSON com três textos (resumo, causa e por que os gates
  não pegaram), e o script cria a branch, o revert e a PR. O modelo não tem terminal nem ferramentas.
- **Gatilho por issue** (além da vigilância): uma consulta periódica com o `gh` procura issues novas. O agente
  investiga e abre a proposta de mudança com a correção; o merge é do responsável. Só são tratadas issues
  criadas pelo responsável do projeto: o repositório é público, e o texto de uma issue alheia pode conter
  instruções plantadas.
- **Duas identidades no Kubernetes**, ambas restritas ao namespace `encontros-tech`: uma **só de leitura**, usada
  pelo script de coleta dos fatos (pods, eventos, Deployments; a IA não chama o cluster), e outra **só para o rollback**, usada pelo script,
  que altera apenas Deployments. Nenhuma lê Secrets nem abre `exec` em pods.
- Esta versão **não usa MCP**: os fatos do Kubernetes são coletados pelo script, com a identidade de leitura. Um
  MCP somente leitura fica como evolução.
- **A barreira é o sistema operacional, não o Hermes.** A política de segurança do Hermes diz que o controle de
  aprovação detecta só padrões destrutivos comuns e não é uma barreira. Por isso o `watch.sh` e a credencial de
  **rollback** ficam em `/opt/agente`, pertencentes ao `root` e ilegíveis para o usuário que roda o agente, e o
  script roda por um timer do `systemd`, não pelo cron do Hermes. O agente só tem a credencial de leitura do
  cluster e o token do GitHub. O `sudo` do usuário do agente exige senha, que o agente não conhece.
- O modo de aprovação do Hermes é definido explicitamente como `manual`, com lista de bloqueios (`gh pr merge`,
  `kubectl delete`, `az ... delete`) como proteção contra erro, e não contra um agente hostil.
- O comportamento (o que fazer em cada caso) está no script e nos seus testes, e não em skills ou instruções
  para o modelo. Cada mensagem do Telegram diz quem age: **Vigia** (script), **Agente** (IA) ou **Você**.
- **Azure, em duas fases**, pela identidade gerenciada da VM, sem segredo guardado: primeiro só leitura (Reader no
  cluster e no banco); depois uma função que apenas inicia o cluster e o banco, usada só com a aprovação do
  responsável no Telegram.
- Token do GitHub só deste repositório; chave do modelo com limite de gasto.
- **Merge:** a proteção da `main` exige PR e os checks, mas não aprovações, então o token do agente, que abre PR,
  também poderia fazer merge. No lab isso é controlado por regra (skill e instruções proibindo o merge) e por
  token de validade curta; o risco é aceito e registrado. Para uso real: segunda conta para o agente e aprovação
  obrigatória na `main`.
- **Prometheus e Grafana** ficam para uma segunda etapa, para diagnóstico e histórico.

## Consequências

- **Positivas:** a aplicação volta sem depender de alguém estar disponível; fica registro do que aconteceu.
- **Medido na rodada de 24/12/2026** (merge da mudança quebrada às 12:15:37 UTC): aplicação **1 min 16 s** fora do
  ar; alerta 65 s depois da queda; rollback e volta 11 s depois do alerta; PR de correção aberta 1 min 44 s
  depois da queda; **nenhuma ação humana para restabelecer** e um merge para corrigir a `main`.
- **Aprendizados da rodada:** na primeira tentativa o vigia não agiu, porque media o deploy pela criação do
  ReplicaSet e um ReplicaSet reaproveitado parecia antigo (corrigido e coberto por teste). A Entrega da mudança
  ruim terminou **verde** porque o rollout acabou vendo a revisão restaurada pelo rollback: verde na Entrega
  não prova que a mudança está no ar.
- **Negativas:** o agente altera o cluster sem aprovação; a VM, o cluster e o banco consomem crédito
  ligados, e o modelo é pago à parte.
- **Risco aceito no lab:** o usuário do agente lê o token do GitHub e a chave da OpenAI, que ele precisa usar;
  ambos têm escopo e limite de gasto reduzidos. Para uso real, isolar o agente por contêiner ou outro usuário.
- **Neutras / trade-offs aceitos:** a issue pode demorar alguns minutos para ser percebida, por causa da consulta
  periódica. Até o merge, a `main` diverge do cluster, e um novo deploy pode
  repetir a falha. Se o nó ou o banco caírem, o agente só avisa e propõe.

## Confirmado na implementação (2026-12-24) e o que falta

- O aviso sai antes do rollback; o script roda fora do Hermes e, por isso, não passa pelo pedido de confirmação. **Confirmado.**
- `approvals.mode` está definido como `manual`. **Confirmado.**
- O token do GitHub do agente **não** é impedido tecnicamente de fazer merge na `main`: o controle é por regra, e o
  risco segue aceito.
- Deploy recente: 15 minutos, medidos pela idade dos pods da revisão atual. **Confirmado.**
- MCP de Kubernetes e skills do Hermes: **não usados** nesta versão.
- **Falta:** gatilho por issue (e o intervalo da consulta), detecção de mudança de esquema do banco, Prometheus e
  Grafana, e a função do Azure que só inicia o cluster e o banco.
