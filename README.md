# code-to-cloud-ai-pipeline

**[English version](README.en.md)**

Do código à nuvem: uma aplicação web em Flask levada a container, a Kubernetes na Azure e a CI/CD no GitHub Actions, com IA usada para especificar a pipeline e, no fim, **um agente de plantão que cuida da aplicação quando um deploy a derruba**.

> **Encontros Tech** é o nome da aplicação de exemplo. O projeto se chama code-to-cloud-ai-pipeline.

![Arquitetura: do código ao cluster, e o agente de plantão](docs/img/arquitetura.png)

## O destaque: um agente de plantão para quando o deploy dá errado

**A IA analisa, explica e prepara a correção. A automação faz o deploy da versão anterior, e o sistema volta em cerca de 1 minuto.**

▶️ **Veja em 3 minutos (sem narração):** [![O agente de plantão em ação](https://img.youtube.com/vi/whauVpvhEb4/maxresdefault.jpg)](https://youtu.be/whauVpvhEb4)

Para testar, uma mudança errada de propósito (nome de imagem inexistente e estratégia `Recreate`) recebeu o merge e derrubou a aplicação. O que aconteceu em seguida, numa rodada real em 24/12/2026:

| | |
|---|---|
| Fora do ar | **1 min 16 s** |
| Da queda ao alerta no Telegram | 65 s (duas verificações seguidas, uma a cada 30 s) |
| Do alerta à aplicação de volta | 11 s, por rollback |
| Da queda à PR de correção aberta pelo agente | 1 min 44 s |
| Ações humanas para restabelecer o serviço | **0**. O único merge humano foi o da PR de correção |

![Linha do tempo da rodada, em escala real](docs/img/agente-linha-do-tempo.png)

### Quem faz o quê

- **Automação (o vigia):** um script em bash, disparado por um timer do `systemd` a cada 30 s. Detecta a queda, avisa no Telegram e faz o rollback. **Não usa IA.**
- **IA (o agente):** depois do rollback, o agente coleta os fatos (o que mudou, o que o cluster registrou), chama o modelo **uma vez** e recebe três textos: o resumo, a causa e por que os gates da pipeline não pegaram o erro. É isso que vira a mensagem do Telegram e o corpo da PR. Sem a IA, a PR diria apenas "reverte a #19", sem causa nenhuma.
- **Script do agente:** cria a branch, o revert e a PR. O modelo não tem terminal nem ferramentas.
- **Você:** o merge da correção é sempre de uma pessoa.

![Mensagens no Telegram: alerta, rollback, diagnóstico e link da PR](docs/img/agente-telegram.jpg)

![A PR aberta pelo agente, com o diff e a explicação da causa](docs/img/agente-pr-20.png)

### Custo

Usar IA não é o que pesa na conta.

| | Custo |
|---|---|
| IA, por incidente | **≈ US$ 0,002** (uma chamada, cerca de 4 mil tokens de entrada) |
| IA, todo o laboratório (5 dias, 10 sessões) | ≈ US$ 0,10, igual ao painel da OpenAI |
| A máquina que fica de plantão | ≈ US$ 1,35 por dia (≈ US$ 41 por mês), estimado pela tabela de preços da Azure |

![Custo mensal do agente de plantão: a barra da IA mal aparece](docs/img/custo-mensal.png)

Só o custo do que é novo (IA e a VM do agente). A nuvem da aplicação (cluster e banco) não está incluída.

### Por que o rollback é tão rápido

![Antes, durante e depois da queda, vistos pelos ReplicaSets](docs/img/agente-replicaset.png)

Cada mudança no molde dos pods cria um ReplicaSet novo, e os antigos ficam guardados com 0 pods. O rollback só reativa o anterior: não reconstrói nada nem baixa imagem nova. A estratégia (`Recreate`) não faz parte do molde, então o rollback não a desfaz. Por isso a PR de correção é necessária.

### Segurança

- Duas contas no Kubernetes, ambas restritas ao namespace da aplicação: uma **só de leitura** e outra **só para o rollback**. Nenhuma lê Secrets.
- A barreira é o sistema operacional, não o agente: o script do vigia e a credencial de rollback pertencem ao `root` e o usuário do agente não os lê.
- O agente nunca faz merge. A proteção da `main` exige PR e checks, e o merge é do responsável.
- Desenho completo, alternativas descartadas e riscos aceitos no [ADR 010](docs/adrs/010-agente-always-on.md).

### O que este lab mostrou (inclusive o que deu errado)

- **Na primeira tentativa o vigia não agiu.** O Kubernetes reaproveita um ReplicaSet antigo quando o molde volta a ser igual a um já usado, e o vigia media a "idade do deploy" pela criação do ReplicaSet. A correção foi medir pela idade dos pods da revisão atual, com teste que cobre o caso.
- **Verde na Entrega não prova que a mudança está no ar.** O deploy da mudança ruim terminou verde porque o rollout acabou vendo a revisão já restaurada pelo rollback.
- **A IA só começa depois do rollback**, quando a aplicação já voltou. Começar na hora da queda, em paralelo, é a evolução natural e fica para um próximo lab.
- Os 13 s da investigação vão do início do agente até a PR aberta: incluem a coleta e a criação da PR (script), além da chamada ao modelo.
- Foi testado apenas na Azure. O desenho não depende dela: pede um cluster Kubernetes e uma máquina que alcance o cluster, o GitHub e o Telegram, em nuvem ou on-premises.

## O caminho, passo a passo

### 1. Aplicação e container

Aplicação Flask com PostgreSQL e migrations (Alembic), sem estado local. A primeira imagem tinha 67 vulnerabilidades, 2 críticas, quase todas do Debian e de programas que a aplicação nem usa. A base passou para Alpine, as bibliotecas Python foram atualizadas e o driver do Postgres passou a ser compilado no build: o scan zerou e a imagem foi de 61 MB para 38 MB. Uma falha do SQLite que o scan não lista foi aceita como risco (a aplicação usa Postgres e não carrega o SQLite) e registrada no TRD.

![Primeiro acesso, com o banco vazio](docs/img/app-primeiro-acesso.png)

![Scan de vulnerabilidades: a imagem base antiga contra a publicada](docs/img/scan-vulnerabilidades.png)

A imagem é pública no Docker Hub e a mesma imagem roda a aplicação e as migrations. Uma tag publicada não é sobrescrita.

![Imagem publicada no Docker Hub](docs/img/docker-hub.png)

### 2. Kubernetes na Azure

Os manifestos foram testados primeiro em um cluster local, antes de gastar com a nuvem. Depois vieram a rede e o cluster AKS (1 nó, camada gratuita), pelo Azure CLI, e o PostgreSQL gerenciado **sem acesso público**: só quem está na mesma rede chega nele. Antes de subir a aplicação, um Job roda o Alembic no cluster e cria a tabela.

![Cluster AKS na Azure](docs/img/aks-cluster.png)

A aplicação sobe com 2 réplicas e um Service do tipo LoadBalancer. O rodapé da página mostra o nome do pod que atendeu cada acesso, e os dois respondem pelo mesmo endereço:

![Duas réplicas respondendo, com nomes de pod diferentes no rodapé](docs/img/duas-replicas.png)

### 3. Pipeline de CI/CD

A pipeline roda no GitHub Actions. No pull request, roda os testes e o lint, valida os manifestos, confere a versão e monta a imagem sem publicar. No merge na `main`, publica a imagem quando ela muda e o workflow de Entrega implanta no cluster: migration, troca dos pods e verificação final. Foram testados os bloqueios: um PR que mudava o código sem subir a versão foi recusado (GATE-004), e outro com a versão errada em um manifesto também (GATE-005). Também foi testado o rollback para a versão anterior, sem publicar imagem.

IA foi usada, com skills, para escrever a especificação ([`docs/pipeline.md`](docs/pipeline.md)) e os arquivos da pipeline. **Não há IA rodando dentro da pipeline.**

![Execuções da pipeline: Entrega verde para a PR de teste e para a PR de correção](docs/img/pipeline-actions.png)

### 4. Documentação

As decisões estão no [TRD](docs/trd.md) e em dez ADRs. Cada ADR diz o que foi decidido, o que foi descartado e por quê.

## Status

| Item | Status | Prova |
|---|---|---|
| Aplicação Flask + PostgreSQL com migrations (Alembic) | Shipped | `src/`; `uv run pytest` → 21 passed |
| Container (multi-stage, usuário não-root, healthcheck) | Shipped | `Dockerfile`; `docker build` verificado |
| Ambiente local com Docker Compose | Shipped | `compose.yaml`; `docker compose up --build` responde 200 em `/health/ready` |
| Manifests Kubernetes (Deployment, Service, Job de migration) | Shipped | `k8s/`; validados com kubeconform |
| Deploy no AKS (Azure) com PostgreSQL privado | Shipped | `docs/adrs/008-*`, `docs/adrs/009-*`, `k8s/README.md`. O ambiente foi removido em 30/12/2026, com o fim do crédito da Azure; os manifestos seguem como registro |
| Documentação de arquitetura (TRD e ADRs) | Shipped | `docs/trd.md`, `docs/adrs/` (10 ADRs) |
| Especificação da pipeline de CI/CD | Shipped | `docs/pipeline.md` |
| Pipeline no GitHub Actions (CI e Entrega) | Shipped | `.github/workflows/`. Publicação da `0.2.0` e da `0.3.0`; deploy com migration, rollback para a `0.1.0` e bloqueio pelos gates de versão |
| Agente always-on (restabelecimento após deploy com falha) | Shipped | `docs/adrs/010-*`, `agent/`. Rodada real em 24/12/2026: queda às 12:16:40, aplicação de volta às 12:17:56, PR de correção às 12:18:24 |

### Fora do escopo deste lab

O lab termina aqui. Ficaram registradas, e não executadas, estas decisões e ideias:

- Redundância na AWS sob demanda, com Terraform: [ADR 004](docs/adrs/004-redundancia-na-aws-sob-demanda.md) e [ADR 005](docs/adrs/005-terraform-apenas-na-aws.md).
- Vault no lugar dos Secrets do Kubernetes: [ADR 006](docs/adrs/006-vault-para-segredos.md) e [ADR 007](docs/adrs/007-secrets-do-kubernetes-ate-a-fase-3.md).
- Observabilidade com Prometheus e Grafana.
- Gatilho do agente por issue do GitHub.
- A IA começar já na queda, em paralelo ao rollback.
- IA dentro da pipeline.

## Arquitetura (o que existe)

- Monólito web em Flask, servido por gunicorn, sem estado local.
- PostgreSQL gerenciado (Azure Database for PostgreSQL Flexible Server), sem acesso público, na mesma VNet do cluster.
- Cluster AKS, namespace próprio, 2 réplicas, exposição por Service `LoadBalancer` em HTTP (sem domínio nem TLS, risco aceito no ADR 001).
- Migrations rodam em um Job antes de cada deploy (ADR 002).
- Agente de plantão numa VM Linux na Azure, fora do cluster (ADR 010).
- Mais detalhes em [`docs/trd.md`](docs/trd.md).

## Rodar localmente

```bash
docker compose up --build          # app em http://127.0.0.1:8000
```

Sem Docker Compose, copie `.env.exemple` para `.env` (a `DATABASE_URL` é obrigatória) e:

```bash
uv sync --frozen
uv run pytest                      # testes
```

Construir a imagem: `docker build --build-arg VERSION=0.3.0 -t encontros-tech:dev .`

## Estrutura do repositório

```text
src/        aplicação Flask
k8s/        manifestos Kubernetes e a ordem de aplicação (k8s/README.md)
agent/      vigia, agente de IA, contas do Kubernetes e testes
docs/       TRD, especificação da pipeline e ADRs
.github/    workflows (CI, gates e Entrega)
```

## Créditos

A aplicação inicial (Encontros Tech) e as skills de agentes foram criadas por **Fabricio Veronez** (DevOps Pro) e são usadas aqui com a permissão e o incentivo dele. Construído na prática durante a Imersão DevOps com IA e a pós-graduação em AIOps. Repositórios de origem: github.com/fabricioveronez/projeto-devops-com-ia-02 e github.com/fabricioveronez/harness-publico.

O que este repositório acrescenta: preparação da aplicação para Kubernetes (migrations, testes), containerização, manifests Kubernetes, migração para a Azure, ADRs e a pipeline de CI/CD.

## Licença

A definir.
