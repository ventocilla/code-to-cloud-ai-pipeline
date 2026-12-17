# syntax=docker/dockerfile:1

FROM ghcr.io/astral-sh/uv:0.13.17 AS uv

# --- Dependências -----------------------------------------------------------
FROM python:3.12.16-alpine3.25 AS builder

# O pacote pronto do psycopg2 embute um OpenSSL próprio, que os scanners não veem.
# Compilado aqui, ele usa o do Alpine, que recebe as correções junto com a imagem base.
RUN apk add --no-cache build-base libpq-dev

COPY --from=uv /uv /usr/local/bin/uv
ENV UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    UV_NO_BINARY_PACKAGE=psycopg2-binary \
    UV_PYTHON_DOWNLOADS=never

WORKDIR /app
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --no-cache

# --- Aplicação --------------------------------------------------------------
FROM python:3.12.16-alpine3.25 AS runtime

# UID numérico: o Kubernetes precisa dele para validar runAsNonRoot
# apk upgrade: traz correções que saíram depois da imagem base
# pip sai da imagem: não é usado em execução e traz vulnerabilidades próprias
RUN apk upgrade --no-cache && \
    apk add --no-cache libpq && \
    addgroup -S -g 10001 app && \
    adduser -S -D -H -u 10001 -G app app && \
    pip uninstall --yes --quiet --root-user-action=ignore pip

WORKDIR /app
COPY --from=builder /app/.venv ./.venv
COPY alembic.ini ./
COPY src ./src

# Versão da tag publicada (docker build --build-arg VERSION=0.1.0)
ARG VERSION=dev
LABEL org.opencontainers.image.title="encontros-tech" \
      org.opencontainers.image.version="${VERSION}"

# WEB_CONCURRENCY é o número de processos do gunicorn
ENV PATH="/app/.venv/bin:${PATH}" \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    SERVICE_VERSION="${VERSION}" \
    WEB_CONCURRENCY=2

USER 10001:10001
EXPOSE 8000

# Usado pelo Docker; no Kubernetes valem as probes dos manifestos
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health/live', timeout=3)"]

# O Job de migration usa a mesma imagem com o comando: alembic upgrade head
CMD ["gunicorn", "--chdir", "src", "--bind", "0.0.0.0:8000", "--worker-tmp-dir", "/dev/shm", "main:app"]
