# Deploy no Kubernetes

Aplique nesta ordem. **Não use `kubectl apply -f k8s/`**: a aplicação subiria junto com as migrations.

```bash
# 1. Namespace e configuração
kubectl apply -f k8s/00-namespace.yaml -f k8s/10-configmap.yaml

# 2. Credenciais. O valor é digitado, para não ficar no histórico do terminal
#    postgresql://usuario:senha@servidor.postgres.database.azure.com:5432/banco?sslmode=require
read -rs DATABASE_URL
kubectl -n encontros-tech create secret generic encontros-tech-secrets \
  --from-literal=database-url="$DATABASE_URL" \
  --from-literal=secret-key="$(openssl rand -hex 32)"
unset DATABASE_URL

# 3. Migrations. Se falhar, não siga para o passo 4
kubectl apply -f k8s/20-migration-job.yaml
kubectl -n encontros-tech wait --for=condition=complete job/encontros-tech-migrate-0-1-0 --timeout=300s

# 4. Aplicação
kubectl apply -f k8s/30-deployment.yaml -f k8s/40-service.yaml
kubectl -n encontros-tech rollout status deployment/encontros-tech

# 5. IP público, na coluna EXTERNAL-IP
kubectl -n encontros-tech get service encontros-tech
```

**Nova versão:** troque `0.1.0` na imagem e nos labels do Job e do Deployment, e `0-1-0` no nome do Job.
Depois, repita os passos 3 e 4.

**Mudou o ConfigMap ou o Secret?** Os pods só leem o valor novo depois de
`kubectl -n encontros-tech rollout restart deployment/encontros-tech`.
