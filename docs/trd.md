# TRD — Technical Requirements Document

> Documento técnico global do projeto. Criado e atualizado via skill `escrever-trd`.
> Cobre o que é global e estável; o detalhe de cada decisão fica nos ADRs.
>
> **Origem:** brainstorm de arquitetura de deploy de 2026-12-15. Projeto didático e de portfólio, com
> economia como restrição.
> **Fora do escopo:** provisionamento da infraestrutura (feito por linha de comando), CI/CD, coleta de
> métricas, domínio e HTTPS.

Estados: **Decidido** (pelo responsável do projeto), **Premissa** (proposta na consolidação, revisada
sem objeção) e **Verificado** (consultado na fonte, com data).

---

## Stack

| Dimensão | Valor |
|---|---|
| Linguagem principal | Python `>=3.12,<3.14` (`.python-version`: 3.12) |
| Runtime / plataforma | Contêiner em Kubernetes gerenciado da DigitalOcean (DOKS) **1.37** |
| Framework principal | Flask 3.0.0, servido por gunicorn 21.2.0 |
| Acesso a dados | SQLAlchemy 2.0.43, psycopg2 2.9.10, Alembic 1.20.1 |
| Banco de dados | **PostgreSQL 18** gerenciado da DigitalOcean |
| Ferramentas de build | Imagem de contêiner (Dockerfile ainda não existe) |
| Gerenciador de pacotes | `uv` (`pyproject.toml` e `uv.lock`) |
| Registry de imagem | Docker Hub (Decidido), imagem pública (Premissa) |

As versões do Kubernetes e do Postgres são premissa: as mais recentes disponíveis. Verificado em
2026-12-15: [DOKS 1.37](https://docs.digitalocean.com/products/kubernetes/details/supported-releases/)
tem suporte até 2027-10-28, e o
[Postgres 18](https://docs.digitalocean.com/products/databases/postgresql/details/limits/) é o padrão
para novos bancos.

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
    subgraph vpc["VPC dedicada · nyc1"]
        lb["Load Balancer<br/>IP público · HTTP :80"]
        subgraph doks["Cluster DOKS 1.37 · 1 nó · sem HA"]
            app["Aplicação<br/>2 réplicas · porta 8000"]
            job["Job de migration<br/>antes de cada deploy"]
        end
        db[("Postgres 18 gerenciado<br/>nó único<br/>aceita só o cluster")]
    end
    user -- "HTTP (ADR 001)" --> lb --> app
    app -- "endereço privado · TLS (ADR 003)" --> db
    job -- "alembic upgrade head (ADR 002)" --> db
    hub -. "imagem" .-> doks
```

### Componentes

| Componente | Definição | Estado |
|---|---|---|
| VPC | Dedicada, contendo apenas o cluster, seu Load Balancer e o banco | Decidido |
| Região | `nyc1` para todos os recursos; a VPC é regional. Não há região na América do Sul ([Verificado](https://docs.digitalocean.com/platform/regional-availability/), 2026-12-15) | Premissa |
| Cluster | DOKS com **1 nó** e control plane **sem HA**, por ser didático; nós podem ser adicionados depois | Decidido |
| Exposição | Service `LoadBalancer`, HTTP pelo IP — [ADR 001](adrs/001-exposicao-http-pelo-ip-do-load-balancer.md) | Decidido |
| Aplicação | Deployment com **2 réplicas** no mesmo nó (Decidido), para atualizar sem interrupção; 2 processos do gunicorn em cada (Premissa) | Decidido |
| Capacidade do nó | Comporta 2 réplicas, mais uma temporária na atualização, o Job de migration e os componentes do Kubernetes | Premissa |
| Probes | Liveness em `/health/live` (não consulta o banco); readiness em `/health/ready` (503 sem banco) | Premissa |
| Migrations | Job com Alembic antes de atualizar a aplicação — [ADR 002](adrs/002-migrations-com-alembic-em-job.md) | Decidido |
| Banco | Postgres gerenciado, acessível só pelo cluster — [ADR 003](adrs/003-postgres-na-vpc-acessivel-so-pelo-cluster.md) | Decidido |
| Dimensão do banco | Nó único, sem standby | Premissa |
| Segredos | `DATABASE_URL` e `SECRET_KEY` em um Secret do Kubernetes; demais variáveis em configuração comum | Premissa |
| Ambientes | Um só | Premissa |

### Restrições para o provisionamento

Verificado na documentação da DigitalOcean em 2026-12-15:

- **HA precisa ser desativada explicitamente na criação.** Desde o DOKS 1.36 ela vem
  [ligada por padrão](https://docs.digitalocean.com/products/kubernetes/details/limits/) e
  [não pode ser desligada depois](https://docs.digitalocean.com/products/kubernetes/how-to/enable-high-availability/).
- **O cluster [não muda de VPC](https://docs.digitalocean.com/products/networking/vpc/how-to/migrate-resources/)
  depois de criado.** A VPC precisa existir antes.
- **As faixas de pods e Services
  [não podem ser ampliadas](https://docs.digitalocean.com/products/kubernetes/how-to/create-clusters/)**
  nem se sobrepor entre si ou a outras VPCs da conta.

Acesso ao banco:

- **A trusted source do cluster deve ser criada logo após o banco, antes do primeiro uso.** A restrição
  de origem [precisa ser configurada](https://docs.digitalocean.com/products/databases/postgresql/how-to/secure/); até lá, o banco aceita conexões de qualquer origem.
  O primeiro fato foi verificado em 2026-12-15; o segundo vem da especificação anterior (Context7,
  2026-12-14) e não foi confirmado nas páginas consultadas depois.
- **Liberar o cluster, não a faixa de rede da VPC.** Os IPs dos pods ficam fora da faixa da VPC, então
  liberá-la poderia bloquear a aplicação. Também daria acesso a qualquer recurso futuro da VPC.

### Conexão com o banco

- `DATABASE_URL` é a única configuração de conexão, no formato
  `postgresql://usuario:senha@endereco-privado:porta/banco?sslmode=require`.
- Se ela faltar, a aplicação tenta `localhost`; a readiness acusa o problema.
- Cada processo do gunicorn usa 1 conexão (medido em 2026-12-15). São 4 com 2 réplicas de 2 processos. O
  menor banco (1 GiB) aceita
  [22 conexões](https://docs.digitalocean.com/products/databases/postgresql/details/limits/). Usar
  threads no gunicorn muda essa conta.
- Conexões encerradas pelo banco são refeitas automaticamente; a tentativa de conexão expira em 3 s.

### Estrutura de pastas dominante

```
alembic.ini          # configuração das migrations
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
| A regra que libera o cluster no banco cobre os IPs dos pods? A documentação não diz | Testar a conexão a partir de um pod no primeiro deploy; alternativa no ADR 003 |
| Dockerfile e manifestos Kubernetes não existem | Próxima etapa, a partir deste documento |
| O campo `technologies` é aceito, mas não é salvo no banco | Decisão de produto; exigiria uma migration |

---

## Requisitos Não-Funcionais

| Dimensão | Requisito |
|---|---|
| Performance | Não definido (projeto didático, tráfego baixo) |
| Disponibilidade / SLA | Sem SLA. Cluster e banco têm nó único: a queda de qualquer um derruba a aplicação. As 2 réplicas cobrem falha de um pod e atualizações, não a perda do nó |
| Recuperação de dados | Backup automático diário, retido por [7 dias](https://docs.digitalocean.com/products/databases/postgresql/how-to/restore-from-backups/) (Verificado, 2026-12-15) |
| Escalabilidade | 2 réplicas fixas, sem escala automática; limite de conexões do banco a considerar ao crescer |
| Segurança | Banco inacessível aos usuários; TLS até o banco; segredos fora do repositório; token de edição fora dos logs e da listagem da API. Usuário acessa em HTTP, risco aceito no ADR 001 |
| Observabilidade | Logs no stdout. Coleta de métricas fora do escopo; `/metrics` não é exposto |

---

## Dependências Externas

| Serviço / Sistema | Tipo | Constraint relevante | Dono |
|---|---|---|---|
| DOKS | Kubernetes gerenciado | Ver "Restrições para o provisionamento" | externo — DigitalOcean |
| Managed PostgreSQL | Banco gerenciado | TLS obrigatório; endereço privado só na mesma VPC; 22 conexões em 1 GiB (Verificado, 2026-12-15) | externo — DigitalOcean |
| Load Balancer | Criado pelo Service do Kubernetes | Não muda de VPC (Verificado, 2026-12-15). O IP público muda se o Service for recriado. Cobrado à parte do cluster | externo — DigitalOcean |
| Docker Hub | Registry de imagens | [100 downloads anônimos a cada 6 h](https://docs.docker.com/docker-hub/usage/pulls/) por IPv4; acima disso, erro 429 (Verificado, 2026-12-15) | externo — Docker |
| jsDelivr | CDN | O navegador carrega dele o Bootstrap e os ícones | externo |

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
| 003 | Postgres na VPC do cluster, acessível só pelo cluster | 2026-12-15 | aceito | [ADR 003](adrs/003-postgres-na-vpc-acessivel-so-pelo-cluster.md) |
