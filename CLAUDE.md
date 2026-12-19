# code-to-cloud-ai-pipeline

Projeto de portfólio e aprendizado: a aplicação de exemplo "Encontros Tech" (Flask + PostgreSQL), levada a container, Kubernetes na Azure e CI/CD. Antes se chamava Encontros Tech; "Encontros Tech" é hoje só o nome da aplicação. O repositório é **público**.

## Créditos

A aplicação inicial (Encontros Tech) e as skills de agentes foram criadas por **Fabricio Veronez** (DevOps Pro) e são usadas aqui com a permissão e o incentivo dele. Construído na prática durante a Imersão DevOps com IA e a pós-graduação em AIOps. Repositórios de origem: github.com/fabricioveronez/projeto-devops-com-ia-02 e github.com/fabricioveronez/harness-publico. O crédito deve permanecer visível. O que este repositório acrescenta: preparação da aplicação para Kubernetes, containerização, manifests Kubernetes, migração para a Azure, ADRs e a pipeline de CI/CD.

## Regras para qualquer sessão

1. Nada de `git push`, PR, tag ou release sem pedido explícito do dono.
2. Não mudar a visibilidade nem o nome do repositório no GitHub.
3. Não reescrever histórico (`rebase`, `filter-repo`, `commit --amend` em commits antigos).
4. Azure, Docker Hub e cluster: só com pedido explícito, mostrando antes o comando e o custo.
5. Achou segredo (token, senha real, chave, `kubeconfig`)? Pare e relate só arquivo, linha e tipo, nunca o valor. O dono revoga e rotaciona primeiro.
6. Não imprimir nem copiar IDs de assinatura, tenant ou conta, nem hostnames completos de recursos. Mascarar nos relatórios.
7. Não criar `LICENSE`: a licença é decisão do dono.
8. Não alterar `.claude/skills`, `.agents`, `.hermes` nem `skills-lock.json`.
9. Usar só a identidade git noreply já configurada.
10. Mostrar o plano antes de alterar e cada mudança em De / Para; commit só depois da aprovação. Escopo estrito: achado fora do pedido é só listado. Um passo por vez.

## Rodar e testar

```bash
uv sync --frozen && uv run pytest        # 21 testes
docker compose up --build                # app em http://127.0.0.1:8000
docker build --build-arg VERSION=0.2.0 -t encontros-tech:dev .
```

`DATABASE_URL` e `SECRET_KEY` são obrigatórias, sem valor padrão (use `.env.exemple` como modelo).

## O que NÃO renomear

Identificadores técnicos continuam com o nome antigo, porque trocá-los afeta Docker Hub, cluster e lockfile: a imagem `vento123/evento-encontros-tech`, o namespace e os recursos Kubernetes `encontros-tech*`, o pacote Python `encontros-tech` (`pyproject.toml`, `uv.lock`) e os recursos Azure (grupo de recursos, cluster e banco; nomes em `docs/trd.md`).

## Onde está cada coisa

- `docs/trd.md`: requisitos técnicos. `docs/adrs/`: decisões. `docs/pipeline.md`: contrato da pipeline.
- `k8s/` e `k8s/README.md`: manifests e ordem de aplicação.
- `.github/workflows/`: CI (`ci.yml`), gates (`gates.yml`) e entrega (`entrega.yml`).
