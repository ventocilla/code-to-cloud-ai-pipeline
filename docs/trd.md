# TRD — Technical Requirements Document

> Documento técnico global do projeto code-to-cloud-ai-pipeline (aplicação de exemplo: Encontros Tech). Criado e atualizado via skill `escrever-trd`.
> Cobre o que é global e estável; o detalhe de cada decisão fica nos ADRs.
>
> **Origem:** brainstorm de arquitetura de deploy de 2026-12-15. Projeto didático e de portfólio, com
> economia como restrição.
> **Fases:** 1 — Azure, ambiente principal (ADR 008); 2 — AWS, redundância sob demanda; 3 — Vault no
> lugar dos Secrets do Kubernetes. As seções descrevem a fase 1, salvo quando indicam outra.
> **Fora do escopo:** execução do provisionamento (Azure por Azure CLI, AWS por Terraform),
> coleta de métricas (Prometheus em segunda etapa), domínio e HTTPS.
> **Implementado fora da pipeline:** agente always-on (ADR 010), sem o gatilho por issue. **Próxima etapa:** a IA
> começar já na queda, em paralelo ao rollback. IA dentro da pipeline segue sem especificação.

Estados: **Decidido** (pelo responsável do projeto), **Premissa** (proposta na consolidação, revisada
sem objeção) e **Verificado** (consultado na fonte, com data).

---

## Stack

| Dimensão | Valor |
|---|---|
| Linguagem principal | Python `>=3.12,<3.14` (`.python-version`: 3.12) |
| Runtime / plataforma | Contêiner no Azure Kubernetes Service (AKS) **1.37** |
| Framework principal | Flask 3.1.3, servido por gunicorn 23.0.0 |
| Acesso a dados | SQLAlchemy 2.0.43, psycopg2 2.9.13, Alembic 1.20.1 |
| Banco de dados | **PostgreSQL 18** no Azure Database for PostgreSQL Flexible Server |
| Ferramentas de build | Imagem de contêiner em dois estágios (`Dockerfile`), sobre `python:3.12.16-alpine3.25`, executada sem root |
| Gerenciador de pacotes | `uv` (`pyproject.toml` e `uv.lock`) |
| Registry de imagem | Docker Hub (Decidido), imagem pública (Premissa) |
| Nome da imagem | `vento123/evento-encontros-tech` (Decidido), a mesma para a aplicação e o Job de migration |
| Tag da imagem | Formato `MAJOR.MINOR.PATCH`, igual à versão do `pyproject.toml` (hoje `0.3.0`), nunca sobrescrita; `latest` não é usada nos manifestos (Decidido) |

**Nova versão da imagem:** a primeira imagem publicada é a `0.1.0`. A partir da segunda, toda imagem criada
para publicação incrementa antes a versão no `pyproject.toml` e no `uv.lock`, para nunca repetir uma tag
(Decidido). O incremento é sempre no `MINOR`
(`0.1.0` → `0.2.0`), inclusive em correções (Decidido). O `MAJOR` só muda quando quem publica indicar (Premissa).
`SERVICE_VERSION` recebe a mesma versão da tag, para logs e métricas mostrarem a versão em execução
(Decidido). É definida no build, com `--build-arg VERSION=<tag>`; sem isso, vale `dev`.

As versões do Kubernetes e do Postgres são premissa: as mais recentes disponíveis. Verificado em
2026-12-17, pelo Azure CLI, em `swedencentral`: AKS 1.37.2 e Postgres 18 disponíveis.

---

## Arquitetura

### Padrão arquitetural

Monólito web em camadas (routers → services → models), sem estado local: os dados ficam só no Postgres,
o que permite executar várias réplicas.

### Topologia

```mermaid
flowchart TB
    user(["Usuários"])
    hub[("Docker Hub<br/>imagem pública")]
    subgraph vnet["VNet dedicada · swedencentral"]
        lb["Load Balancer<br/>IP público · HTTP :80"]
        subgraph aks["Cluster AKS 1.37 · 1 nó · camada Free"]
            app["Aplicação<br/>2 réplicas · porta 8000"]
            job["Job de migration<br/>antes de cada deploy"]
            secret["Secret<br/>credenciais"]
        end
        db[("Postgres 18 Flexible Server<br/>nó único · subnet delegada<br/>sem acesso público")]
    end
    user -- "HTTP (ADR 001)" --> lb --> app
    app -- "DNS privado · TLS (ADR 009)" --> db
    job -- "alembic upgrade head (ADR 002)" --> db
    secret -. "credenciais (ADR 007)" .-> app
    secret -.-> job
    hub -. "imagem" .-> aks
```

### Componentes

| Componente | Definição | Estado |
|---|---|---|
| Rede | VNet própria `10.20.0.0/16`: subnet do cluster `10.20.0.0/24` e subnet delegada do banco `10.20.1.0/28` | Decidido; faixas Premissa |
| Região | `swedencentral`, a mais barata entre as europeias comparadas para o nó (Verificado, 2026-12-17) | Decidido |
| Cluster | AKS com **1 nó** `Standard_B2ls_v2` (2 vCPU, 4 GiB), disco de 32 GiB, camada Free; Azure CNI overlay, pods em `10.244.0.0/16` | Decidido; dimensões Premissa |
| Exposição | Service `LoadBalancer`, HTTP pelo IP — [ADR 001](adrs/001-exposicao-http-pelo-ip-do-load-balancer.md) | Decidido |
| Aplicação | Deployment com **2 réplicas** no mesmo nó (Decidido), para atualizar sem interrupção; 2 processos do gunicorn em cada (Premissa) | Decidido |
| Capacidade do nó | Comporta 2 réplicas, mais uma temporária na atualização, o Job de migration e os componentes do Kubernetes. Rever na fase 3, por causa do Vault | Premissa |
| Manifestos | `k8s/`, aplicados em ordem, com o Job antes da aplicação; passo a passo em [`k8s/README.md`](../k8s/README.md) | Decidido |
| Recursos por pod | Reserva de 50m de CPU e 128Mi de memória, limite de 256Mi. Uso medido de cerca de 110 MB, com pouca carga (2026-12-17) | Premissa |
| Execução | Sem root, sistema de arquivos somente leitura, sem capabilities | Premissa |
| Probes | Liveness em `/health/live` (não consulta o banco); readiness em `/health/ready` (503 sem banco) | Premissa |
| Migrations | Job com Alembic antes de atualizar a aplicação — [ADR 002](adrs/002-migrations-com-alembic-em-job.md) | Decidido |
| Banco | Flexible Server com acesso privado — [ADR 009](adrs/009-postgres-com-acesso-privado-na-vnet.md) | Decidido |
| Dimensão do banco | `Standard_B1ms`, 32 GiB, sem alta disponibilidade | Premissa |
| Segredos | `DATABASE_URL` e `SECRET_KEY` no Secret `encontros-tech-secrets` (chaves `database-url` e `secret-key`), criado por linha de comando e fora do repositório, até a fase 3 — [ADR 007](adrs/007-secrets-do-kubernetes-ate-a-fase-3.md). Demais variáveis em ConfigMap | Decidido; ConfigMap Premissa |
| Ambientes | Um só na nuvem; desenvolvimento local com Docker Compose (`compose.yaml`), na mesma ordem do deploy: banco, migrations, aplicação | Premissa |

### Escolhas dos manifestos

- **Job de migration.** A aplicação não cria tabelas, então o Job é obrigatório: sem ele, os pods sobem,
  mas as páginas que consultam eventos retornam erro 500. Roda antes da aplicação e de novo a cada versão
  que muda o banco ([ADR 002](adrs/002-migrations-com-alembic-em-job.md)).
- **Sem PodDisruptionBudget.** Ele reserva um mínimo de pods durante a manutenção de um nó, e depende de
  outro nó para receber os substitutos. Com um nó só, travaria a manutenção, e não protege contra a queda
  do nó. Reavaliar se o cluster passar a ter dois nós ou mais.
- **Sem Ingress.** Há um único serviço, em HTTP pelo IP
  ([ADR 001](adrs/001-exposicao-http-pelo-ip-do-load-balancer.md)).

### Restrições para o provisionamento

Verificado em 2026-12-17:

- **A assinatura não cria Postgres em `eastus`** (consulta pelo Azure CLI).
- **O banco não troca de modo de acesso, VNet nem subnet depois de criado**, e a subnet delegada só
  recebe Flexible Servers
  ([rede](https://learn.microsoft.com/en-us/azure/postgresql/network/concepts-networking-private)).
- **Capacidade varia na região.** O banco `Standard_B1ms` falhou sem zona definida e na zona 2, e foi criado na
  zona 3 (Verificado, 2026-12-17). Ao recriar, pode ser preciso tentar outra zona ou tamanho.
- **Cota de 4 vCPUs** na assinatura: um nó de 2 vCPUs deixa margem para o nó temporário de atualização.
- A [documentação](https://learn.microsoft.com/en-us/azure/aks/use-system-pools) diz que o nó principal
  do AKS não aceita série B e pede 4 vCPUs. Na prática, o cluster foi criado com um nó `Standard_B2ls_v2`
  (Verificado, 2026-12-17). O `Standard_B2als_v2`, escolhido antes, falhou por falta de capacidade.

### Custo e desligamento

Preço de tabela em 2026-12-17, ligado: cerca de US$ 82 por mês (US$ 0,11 por hora), entre nó, discos,
Load Balancer, 2 IPs, banco e DNS privado.

O crédito do Free Trial termina em **2026-12-27**; depois disso os recursos são desativados.

- **Pausar:** `az aks stop` e `az postgres flexible-server stop`. Discos continuam cobrados, e Load
  Balancer e IPs podem continuar. A Azure religa o banco após 7 dias.
- **Religar:** primeiro o banco, depois o cluster.
- **Apagar:** `az group delete -n rg-encontros-tech`. Sem custo, mas os dados são perdidos.

### Conexão com o banco

- `DATABASE_URL` é a única configuração de conexão, no formato
  `postgresql://usuario:senha@servidor.postgres.database.azure.com:5432/banco?sslmode=require`.
- Se ela faltar, a aplicação tenta `localhost`; a readiness acusa o problema.
- Cada processo do gunicorn usa 1 conexão (medido em 2026-12-15). São 4 com 2 réplicas de 2 processos.
  O servidor `B1ms` tem `max_connections` 50 (Verificado, 2026-12-17). Usar threads no gunicorn muda essa conta.
- Conexões encerradas pelo banco são refeitas automaticamente; a tentativa de conexão expira em 3 s.

### Agente always-on (implementado)

Numa VM Linux na Azure, fora do cluster, um vigia em bash (`watch.sh`, disparado por um timer do `systemd` a cada
30 s) testa `/health/ready`, avisa pelo Telegram e faz rollback quando um deploy recente derruba a aplicação. Em
seguida um agente (`ia.sh`) coleta os fatos, chama o modelo uma vez para escrever o diagnóstico e abre a proposta de
mudança que reverte o código; o merge é do responsável. O acesso ao cluster usa identidades separadas de leitura e
de rollback, sem acesso a Secrets. O gatilho por issue ainda não foi implementado. Código em `agent/`; desenho,
limites e acessos em [ADR 010](adrs/010-agente-always-on.md).

### Fase 2 — Redundância na AWS

Criada só quando necessário, para teste ou falha da Azure — [ADR 004](adrs/004-redundancia-na-aws-sob-demanda.md).
Provisionada com Terraform — [ADR 008](adrs/008-azure-como-ambiente-principal.md).

```mermaid
flowchart LR
    subgraph az["Azure · principal"]
        copia["Cópia diária<br/>(tarefa no cluster)"]
        pg[("Postgres")]
    end
    subgraph aws["AWS"]
        s3[("S3<br/>permanente")]
        subgraph demanda["VPC · criada sob demanda"]
            eks["EKS<br/>2 réplicas"]
            rds[("RDS Postgres<br/>aceita só o cluster")]
        end
    end
    pg --> copia --> s3
    s3 -. "restauração" .-> rds
    eks --> rds
```

| Componente | Definição | Estado |
|---|---|---|
| Serviços | EKS 1.37 e RDS for PostgreSQL 18, nas mesmas versões da fase 1. Ambos com suporte ([EKS](https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions.html), [RDS](https://docs.aws.amazon.com/AmazonRDS/latest/PostgreSQLReleaseNotes/postgresql-release-calendar.html); Verificado, 2026-12-15) | Serviços Decidido; versões Premissa |
| Cópia do banco | Diária, enviada da Azure para o S3 | Decidido |
| Execução da cópia | Tarefa agendada no cluster da Azure, de dentro da VNet do banco, com credencial da AWS que só permite gravar no bucket | Premissa |
| Região | `us-east-1` para todos os recursos da AWS | Decidido |
| Rede | VPC própria; RDS sem acesso público, aceitando só o cluster; HTTP pelo endereço do Load Balancer | Premissa |
| Segredos | Secret do Kubernetes, como na fase 1 — [ADR 007](adrs/007-secrets-do-kubernetes-ate-a-fase-3.md) | Decidido |
| Dimensão | 1 nó, 2 réplicas, RDS em nó único, como na fase 1 | Premissa |
| Terraform | Provider AWS 6.x (6.75.0 em 2026-12-15). Dois conjuntos separados: **permanente** (bucket das cópias) e **sob demanda** (VPC, EKS, RDS), para que destruir o ambiente não apague as cópias | Premissa |
| Estado do Terraform | Em S3, com trava nativa (`use_lockfile`); a trava por DynamoDB está [obsoleta](https://developer.hashicorp.com/terraform/language/backend/s3) (Verificado, 2026-12-15) | Premissa |

**Ativação:** criar o ambiente → criar o Secret com as credenciais → restaurar a última cópia → aplicar as migrations → publicar a aplicação
→ divulgar o novo endereço. **Depois:** devolver os dados à Azure e destruir o ambiente.

**Efeito na fase 1:** manter os manifestos portáveis, separando o que for específico da Azure.

### Fase 3 — Vault no lugar dos Secrets

Começa depois da fase 2 — [ADR 007](adrs/007-secrets-do-kubernetes-ate-a-fase-3.md). Desenho definido no
[ADR 006](adrs/006-vault-para-segredos.md): um Vault em cada nuvem, com armazenamento persistente e
desbloqueio manual; o Agent Injector entrega as credenciais aos pods, sem Secret do Kubernetes.

Pontos a tratar nos manifestos (verificados na documentação e no chart 0.35.0 em 2026-12-17):

- O Job precisa de `agent-pre-populate-only`; sem isso, o contêiner auxiliar não encerra e o Job não termina.
- Por padrão, o pod sobe sem credenciais se o injetor estiver fora do ar (`failurePolicy: Ignore`).
- O auxiliar reserva 250m de CPU por pod e o Vault vem sem TLS; os dois precisam de ajuste.

### Estrutura de pastas dominante

```
alembic.ini          # configuração das migrations
k8s/                 # manifestos do Kubernetes
src/
├── main.py          # criação da aplicação Flask
├── core/            # configuração, banco e logging
├── migrations/      # migrations do Alembic
├── routers/         # API JSON, páginas HTML e health checks
├── services/        # regras de negócio
├── models/          # modelos SQLAlchemy
├── schemas/         # validação com Pydantic
├── templates/       # páginas Jinja2
├── static/          # CSS e JavaScript
└── tests/           # testes
```

### Módulos / camadas principais

| Módulo | Responsabilidade |
|---|---|
| `core/settings.py` | Lê a configuração do ambiente; sem `SECRET_KEY` a aplicação não sobe |
| `core/database.py` | Conexões, sessões e verificação do banco |
| `routers/` | Rotas HTTP |
| `services/event_service.py` | Criação, consulta e edição de eventos |

### Pendências

| Pendência | O que destrava |
|---|---|
| Fase 3: onde guardar as chaves de desbloqueio e o token inicial do Vault | Definir antes de instalar o Vault; nunca no repositório |
| Fase 3: TLS entre os pods e o Vault, e recusa de pods sem credenciais | Definir ao especificar os manifestos da fase 3 |
| Fase 2: a conta AWS está no plano gratuito (crédito de US$ 152,79, expira em 2027-01-27; Verificado, 2026-12-17). EKS e RDS respondem a consultas, mas a criação não foi testada. Os tipos de nó elegíveis não incluem `t3.medium`; o equivalente é `c7i-flex.large` | Confirmar na criação do ambiente, dentro do prazo do crédito |
| Fase 2: como devolver os dados à Azure após uma falha | Definir na especificação da fase 2 |
| [CVE-2026-152923](https://osv.dev/vulnerability/CVE-2026-152923) no SQLite da imagem, sem correção no Alpine e não apontada pelo Docker Scout. Aceita por ora: a aplicação usa Postgres e não carrega o SQLite (Verificado, 2026-12-17) | Conferir se o Alpine já tem a correção antes de publicar a `0.1.0`; o build a aplica com `apk upgrade` |
| O campo `technologies` é aceito, mas não é salvo no banco | Decisão de produto; exigiria uma migration |

---

## Requisitos Não-Funcionais

| Dimensão | Requisito |
|---|---|
| Performance | Não definido (projeto didático, tráfego baixo) |
| Disponibilidade / SLA | Sem SLA. Cluster e banco têm nó único: a queda de qualquer um derruba a aplicação. As 2 réplicas cobrem falha de um pod e atualizações, não a perda do nó. |
| Recuperação de dados | Backup automático do serviço, retido por 7 dias (padrão; Premissa). Fase 2: cópia diária também na AWS; perda de até um dia de dados |
| Escalabilidade | 2 réplicas fixas, sem escala automática; limite de conexões do banco a considerar ao crescer |
| Segurança | Banco inacessível aos usuários; TLS até o banco; credenciais da aplicação fora do repositório, em Secret do Kubernetes até a fase 3 (risco aceito no ADR 007); token de edição fora dos logs e da listagem da API. Usuário acessa em HTTP, risco aceito no ADR 001 |
| Observabilidade | Logs no stdout. `/metrics` não é exposto; Prometheus e Grafana ficam para a segunda etapa do agente ([ADR 010](adrs/010-agente-always-on.md)) |

---

## Dependências Externas

| Serviço / Sistema | Tipo | Constraint relevante | Dono |
|---|---|---|---|
| AKS | Kubernetes gerenciado | Ver "Restrições para o provisionamento" | externo — Microsoft |
| PostgreSQL Flexible Server | Banco gerenciado | Acesso privado; é religado após 7 dias parado | externo — Microsoft |
| Azure Load Balancer | Criado pelo AKS | Cobrado à parte; o IP muda se o Service for recriado | externo — Microsoft |
| AWS (EKS, RDS, S3) | Fase 2, redundância | Ativação manual; só o S3 fica permanente | externo — AWS |
| HashiCorp Vault | Fase 3, cofre de segredos no cluster | Volta bloqueado a cada reinício; Kubernetes 1.37 testado no chart, mas fora da lista de suporte oficial (Verificado, 2026-12-17) | interno |
| Docker Hub | Registry de imagens | [100 downloads anônimos a cada 6 h](https://docs.docker.com/docker-hub/usage/pulls/) por IPv4; acima disso, erro 429 (Verificado, 2026-12-15) | externo — Docker |
| jsDelivr | CDN | O navegador carrega dele o Bootstrap 5.3.0 e os ícones, estes sem versão fixa: podem mudar sem deploy | externo |
| Google Fonts | CDN | O navegador carrega dele a fonte Inter | externo — Google |

---

## Padrões

### Testes

| Item | Valor |
|---|---|
| Framework | pytest 8.3.4 |
| Comando completo | `uv run pytest` |
| Cobertura mínima | não definida |
| Estratégia | Unitários e de rotas, sem banco externo (SQLite em memória); um teste garante que as migrations correspondem aos modelos |

### Estilo de código

- **Linter:** não configurado
- **Formatter:** não configurado
- **Convenções de nomenclatura:** snake_case para funções e módulos, PascalCase para classes

### Error handling

Erros de domínio são exceções próprias dos services (ex.: `EventNotFoundError`), traduzidas em respostas
HTTP pelos routers.

### Logging

- **Formato:** texto no stdout
- **Nível padrão:** INFO; DEBUG quando `DEBUG=true`
- **Biblioteca:** `logging` da biblioteca padrão
- **Regra:** registrar a rota, nunca a URL completa, que pode conter o token de edição

### Autenticação / autorização

Não há login. Quem possui o token de edição de um evento pode alterá-lo.

---

## Decisões Globais (ADRs)

| # | Título | Data | Status | Link |
|---|--------|------|--------|------|
| 001 | Exposição em HTTP pelo IP do Load Balancer, sem domínio | 2026-12-15 | aceito | [ADR 001](adrs/001-exposicao-http-pelo-ip-do-load-balancer.md) |
| 002 | Migrations com Alembic em um Job antes de cada deploy | 2026-12-15 | aceito | [ADR 002](adrs/002-migrations-com-alembic-em-job.md) |
| 003 | ~~Postgres na VPC do cluster, acessível só pelo cluster~~ | 2026-12-15 | obsoleto, substituído pelo 009 | [ADR 003](adrs/003-postgres-na-vpc-acessivel-so-pelo-cluster.md) |
| 004 | Redundância na AWS criada sob demanda, a partir de cópia diária do banco | 2026-12-15 | aceito | [ADR 004](adrs/004-redundancia-na-aws-sob-demanda.md) |
| 005 | ~~Terraform apenas na AWS; DigitalOcean por linha de comando~~ | 2026-12-15 | obsoleto, substituído pelo 008 | [ADR 005](adrs/005-terraform-apenas-na-aws.md) |
| 006 | ~~Vault no lugar dos Secrets do Kubernetes~~ | 2026-12-17 | obsoleto, substituído pelo 007 | [ADR 006](adrs/006-vault-para-segredos.md) |
| 007 | Secrets do Kubernetes nas fases 1 e 2, Vault na fase 3 | 2026-12-17 | aceito | [ADR 007](adrs/007-secrets-do-kubernetes-ate-a-fase-3.md) |
| 008 | Azure como ambiente principal, criado pelo Azure CLI | 2026-12-17 | aceito | [ADR 008](adrs/008-azure-como-ambiente-principal.md) |
| 009 | Postgres sem acesso público, na VNet do cluster | 2026-12-17 | aceito | [ADR 009](adrs/009-postgres-com-acesso-privado-na-vnet.md) |
| 010 | Agente always-on para restabelecer a aplicação após um deploy com falha | 2026-12-20 | aceito | [ADR 010](adrs/010-agente-always-on.md) |
