# code-to-cloud-ai-pipeline

**[Versão em português](README.md)**

From code to the cloud: a Flask web application taken to a container, to Kubernetes on Azure and to CI/CD on GitHub Actions, with AI used to specify the pipeline and, at the end, **an on-call agent that looks after the application when a deploy takes it down**.

> **Encontros Tech** is the name of the sample application. The project is called code-to-cloud-ai-pipeline.
>
> The documentation (TRD, pipeline spec and ADRs) is in Portuguese. So are the application's screens and the agent's messages shown in the screenshots.

![Architecture: from code to cluster, and the on-call agent](docs/img/en/arquitetura.png)

## The highlight: an on-call agent for when a deploy goes wrong

**The AI analyzes, explains and prepares the fix. The automation deploys the previous version, and the system is back in about 1 minute.**

▶️ **Watch it in 3 minutes (no narration):** [![The on-call agent in action](https://img.youtube.com/vi/joNCuC7xMaY/maxresdefault.jpg)](https://youtu.be/joNCuC7xMaY)

To test it, a deliberately broken change (a non-existent image name and the `Recreate` strategy) was merged and took the application down. What happened next, in a real run on Dec 24, 2026:

| | |
|---|---|
| Offline | **1 min 16 s** |
| From the outage to the Telegram alert | 65 s (two consecutive checks, one every 30 s) |
| From the alert to the application being back | 11 s, by rollback |
| From the outage to the fix PR opened by the agent | 1 min 44 s |
| Human actions to restore the service | **0**. The only human merge was the fix PR |

![Timeline of the run, to scale](docs/img/en/linha-do-tempo.png)

### Who does what

- **Automation (the watcher):** a bash script fired by a `systemd` timer every 30 s. It detects the outage, alerts on Telegram and does the rollback. **It uses no AI.**
- **AI (the agent):** after the rollback, the agent collects the facts (what changed, what the cluster recorded), calls the model **once** and gets three texts back: the summary, the cause and why the pipeline gates did not catch the error. That is what becomes the Telegram message and the PR body. Without the AI, the PR would only say "reverts #19", with no cause at all.
- **Agent script:** creates the branch, the revert and the PR. The model has no terminal and no tools.
- **You:** merging the fix is always up to a person.

![Telegram messages: alert, rollback, diagnosis and PR link](docs/img/agente-telegram.jpg)

![The PR opened by the agent, with the diff and the explanation of the cause](docs/img/agente-pr-20.png)

### Cost

Using AI is not what weighs on the bill.

| | Cost |
|---|---|
| AI, per incident | **≈ US$ 0.002** (one call, about 4 thousand input tokens) |
| AI, the whole lab (5 days, 10 sessions) | ≈ US$ 0.10, same as the OpenAI dashboard |
| The machine that stays on call | ≈ US$ 1.35 a day (≈ US$ 41 a month), estimated from Azure's price list |

![Monthly cost of the on-call agent: the AI bar barely shows](docs/img/en/custo-mensal.png)

Only the cost of what is new (the AI and the agent's VM). The application's own cloud (cluster and database) is not included.

### Why the rollback is so fast

![Before, during and after the outage, seen through the ReplicaSets](docs/img/en/replicaset.png)

Every change to the pod template creates a new ReplicaSet, and the old ones are kept with 0 pods. The rollback only reactivates the previous one: it rebuilds nothing and pulls no new image. The strategy (`Recreate`) is not part of the template, so the rollback does not undo it. That is why the fix PR is needed.

### Security

- Two Kubernetes accounts, both restricted to the application's namespace: one **read-only** and one **for the rollback only**. Neither can read Secrets.
- The barrier is the operating system, not the agent: the watcher script and the rollback credential belong to `root`, and the agent's user cannot read them.
- The agent never merges. The `main` protection requires a PR and checks, and the merge belongs to the owner.
- Full design, discarded alternatives and accepted risks in [ADR 010](docs/adrs/010-agente-always-on.md) (in Portuguese).

### What this lab showed (including what went wrong)

- **The first time, the watcher did not act.** Kubernetes reuses an old ReplicaSet when the template goes back to one already used, and the watcher measured "deploy age" by the ReplicaSet's creation time. The fix was to measure by the age of the pods of the current revision, with a test covering the case.
- **A green Delivery does not prove the change is live.** The deploy of the bad change ended green because the rollout ended up seeing the revision the rollback had already restored.
- **The AI only starts after the rollback**, when the application is already back. Starting at the moment of the outage, in parallel, is the natural evolution and is left for a next lab.
- The 13 s of investigation run from the agent's start to the PR being opened: they include collecting facts and creating the PR (scripts), besides the model call.
- It was tested only on Azure. The design does not depend on it: it needs a Kubernetes cluster and a machine that can reach the cluster, GitHub and Telegram, in the cloud or on-premises.

## The path, step by step

### 1. Application and container

Flask application with PostgreSQL and migrations (Alembic), with no local state. The first image had 67 vulnerabilities, 2 of them critical, almost all from Debian and from programs the application does not even use. The base moved to Alpine, the Python libraries were updated and the Postgres driver started being compiled at build time: the scan went to zero and the image went from 61 MB to 38 MB. One SQLite flaw that the scan does not list was accepted as a risk (the application uses Postgres and does not load SQLite) and recorded in the TRD.

![First access, with an empty database](docs/img/app-primeiro-acesso.png)

![Vulnerability scan: the old base image against the published one](docs/img/scan-vulnerabilidades.png)

The image is public on Docker Hub, and the same image runs the application and the migrations. A published tag is never overwritten.

![Image published on Docker Hub](docs/img/docker-hub.png)

### 2. Kubernetes on Azure

The manifests were first tested on a local cluster, before spending on the cloud. Then came the network and the AKS cluster (1 node, free tier), through the Azure CLI, and the managed PostgreSQL **with no public access**: only whoever is on the same network reaches it. Before the application starts, a Job runs Alembic in the cluster and creates the table.

![AKS cluster on Azure](docs/img/aks-cluster.png)

The application comes up with 2 replicas and a LoadBalancer Service. The page footer shows the name of the pod that served each request, and both answer at the same address:

![Two replicas answering, with different pod names in the footer](docs/img/duas-replicas.png)

### 3. CI/CD pipeline

The pipeline runs on GitHub Actions. On a pull request it runs the tests and lint, validates the manifests, checks the version and builds the image without publishing. On merge to `main` it publishes the image when it changes, and the `Entrega` (delivery) workflow deploys to the cluster: migration, pod swap and final verification. The blocks were tested: a PR that changed code without bumping the version was refused (GATE-004), and so was another with the wrong version in a manifest (GATE-005). A rollback to the previous version, without publishing an image, was also tested.

AI was used, with skills, to write the specification ([`docs/pipeline.md`](docs/pipeline.md)) and the pipeline files. **There is no AI running inside the pipeline.**

![Pipeline runs: green delivery for the test PR and for the fix PR](docs/img/pipeline-actions.png)

### 4. Documentation

The decisions are in the [TRD](docs/trd.md) and in ten ADRs. Each ADR says what was decided, what was discarded and why.

## Status

| Item | Status | Proof |
|---|---|---|
| Flask + PostgreSQL application with migrations (Alembic) | Shipped | `src/`; `uv run pytest` → 21 passed |
| Container (multi-stage, non-root user, healthcheck) | Shipped | `Dockerfile`; `docker build` verified |
| Local environment with Docker Compose | Shipped | `compose.yaml`; `docker compose up --build` answers 200 on `/health/ready` |
| Kubernetes manifests (Deployment, Service, migration Job) | Shipped | `k8s/`; validated with kubeconform |
| Deploy on AKS (Azure) with private PostgreSQL | Shipped | `docs/adrs/008-*`, `docs/adrs/009-*`, `k8s/README.md`. The environment was removed on Dec 30, 2026, when the Azure credit ended; the manifests remain as a record |
| Architecture documentation (TRD and ADRs) | Shipped | `docs/trd.md`, `docs/adrs/` (10 ADRs) |
| CI/CD pipeline specification | Shipped | `docs/pipeline.md` |
| Pipeline on GitHub Actions (CI and Entrega) | Shipped | `.github/workflows/`. Publication of `0.2.0` and `0.3.0`; deploy with migration, rollback to `0.1.0` and blocking by the version gates |
| Always-on agent (recovery after a failed deploy) | Shipped | `docs/adrs/010-*`, `agent/`. Real run on Dec 24, 2026: outage at 12:16:40, application back at 12:17:56, fix PR at 12:18:24 |

### Out of scope for this lab

The lab ends here. These decisions and ideas were recorded, not executed:

- On-demand redundancy on AWS, with Terraform: [ADR 004](docs/adrs/004-redundancia-na-aws-sob-demanda.md) and [ADR 005](docs/adrs/005-terraform-apenas-na-aws.md).
- Vault in place of Kubernetes Secrets: [ADR 006](docs/adrs/006-vault-para-segredos.md) and [ADR 007](docs/adrs/007-secrets-do-kubernetes-ate-a-fase-3.md).
- Observability with Prometheus and Grafana.
- Triggering the agent from a GitHub issue.
- The AI starting right at the outage, in parallel with the rollback.
- AI inside the pipeline.

## Architecture (what exists)

- Flask web monolith, served by gunicorn, with no local state.
- Managed PostgreSQL (Azure Database for PostgreSQL Flexible Server), with no public access, on the same VNet as the cluster.
- AKS cluster, own namespace, 2 replicas, exposed through a `LoadBalancer` Service over HTTP (no domain or TLS, a risk accepted in ADR 001).
- Migrations run in a Job before every deploy (ADR 002).
- On-call agent on a Linux VM in Azure, outside the cluster (ADR 010).
- More details in [`docs/trd.md`](docs/trd.md).

## Run locally

```bash
docker compose up --build          # app at http://127.0.0.1:8000
```

Without Docker Compose, copy `.env.exemple` to `.env` (`DATABASE_URL` is required) and:

```bash
uv sync --frozen
uv run pytest                      # tests
```

Build the image: `docker build --build-arg VERSION=0.3.0 -t encontros-tech:dev .`

## Repository layout

```text
src/        Flask application
k8s/        Kubernetes manifests and the order to apply them (k8s/README.md)
agent/      watcher, AI agent, Kubernetes accounts and tests
docs/       TRD, pipeline specification and ADRs
.github/    workflows (CI, gates and Entrega)
```

## Credits

The initial application (Encontros Tech) and the agent skills were created by **Fabricio Veronez** (DevOps Pro) and are used here with his permission and encouragement. Built hands-on during the DevOps with AI Immersion and the AIOps postgraduate course. Source repositories: github.com/fabricioveronez/projeto-devops-com-ia-02 and github.com/fabricioveronez/harness-publico.

What this repository adds: preparing the application for Kubernetes (migrations, tests), containerization, Kubernetes manifests, the migration to Azure, ADRs and the CI/CD pipeline.

## License

To be defined.
