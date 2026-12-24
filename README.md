# code-to-cloud-ai-pipeline

Do código à nuvem: uma aplicação web em Flask levada a container, a Kubernetes na Azure e a CI/CD, com skills de IA usadas para especificar a pipeline e gerar o YAML.

> **Encontros Tech** é o nome da aplicação de exemplo. O projeto se chama code-to-cloud-ai-pipeline.

## Status

| Item | Status | Prova |
|---|---|---|
| Aplicação Flask + PostgreSQL com migrations (Alembic) | Shipped | `src/`; `uv run pytest` → 21 passed |
| Container (multi-stage, usuário não-root, healthcheck) | Shipped | `Dockerfile`; `docker build` verificado |
| Ambiente local com Docker Compose | Shipped | `compose.yaml`; `docker compose up --build` responde 200 em `/health/ready` |
| Manifests Kubernetes (Deployment, Service, Job de migration) | Shipped | `k8s/`; validados com kubeconform |
| Deploy no AKS (Azure) com PostgreSQL privado | Shipped | `docs/adrs/008-*`, `docs/adrs/009-*`, `k8s/README.md`. O ambiente é ligado sob demanda |
| Documentação de arquitetura (TRD e ADRs) | Shipped | `docs/trd.md`, `docs/adrs/` (10 ADRs) |
| Especificação da pipeline de CI/CD | Shipped | `docs/pipeline.md` |
| Pipeline no GitHub Actions (CI e Entrega) | Shipped | `.github/workflows/`. Exercitados na `main`: publicação da `0.2.0` e, já pelo CI, da `0.3.0`; deploy com migration, rollback para a `0.1.0` e bloqueio pelos gates de versão |
| Agente always-on (restabelecimento após deploy com falha) | Shipped | `docs/adrs/010-*`, `agent/`. Rodada real em 24/12/2026: queda às 12:16:40, aplicação de volta às 12:17:56, PR de correção às 12:18:24. Falta o gatilho por issue |
| IA dentro da pipeline | Planned | Não existe. As skills foram usadas para gerar a spec e o YAML, e não rodam no CI |
| Redundância na AWS sob demanda (fase 2) | Planned | `docs/adrs/004-*` |
| Vault no lugar dos Secrets do Kubernetes (fase 3) | Planned | `docs/adrs/006-*`, `docs/adrs/007-*` |
| Observabilidade (além das métricas Prometheus da aplicação) | Planned | `docs/pipeline.md`, seção "Fora do escopo" |

## Arquitetura (o que existe)

- Monólito web em Flask, servido por gunicorn, sem estado local.
- PostgreSQL gerenciado (Azure Database for PostgreSQL Flexible Server), sem acesso público, na mesma VNet do cluster.
- Cluster AKS, namespace próprio, 2 réplicas, exposição por Service `LoadBalancer` em HTTP (sem domínio nem TLS, risco aceito no ADR 001).
- Migrations rodam em um Job antes de cada deploy (ADR 002).
- Diagrama: ver `docs/trd.md`.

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

## Créditos

A aplicação inicial (Encontros Tech) e as skills de agentes foram criadas por **Fabricio Veronez** (DevOps Pro) e são usadas aqui com a permissão e o incentivo dele. Construído na prática durante a Imersão DevOps com IA e a pós-graduação em AIOps. Repositórios de origem: github.com/fabricioveronez/projeto-devops-com-ia-02 e github.com/fabricioveronez/harness-publico.

O que este repositório acrescenta: preparação da aplicação para Kubernetes (migrations, testes), containerização, manifests Kubernetes, migração para a Azure, ADRs e a pipeline de CI/CD.

## Licença

A definir.
