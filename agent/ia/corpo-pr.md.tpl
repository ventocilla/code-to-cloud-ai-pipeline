Aberta pelo agente Hermes (ADR 010). O merge é do responsável.

**Ação: necessita merge urgente.** Até o merge, a `main` continua com a mudança errada e um novo deploy repete a queda.

## O que aconteceu
- Início do incidente: {{INICIO}}
- Ação do vigia: {{ACAO}}
- Aplicação restabelecida: {{RESTABELECIDA}}

## Causa
{{CAUSA}}

Mudança que causou o problema (merge `{{CURTO}}`{{PR_REF}}):

```diff
{{DIFF}}
```

## O que já foi feito
{{FEITO}}

## O que esta PR faz
Reverte o merge `{{CURTO}}` e devolve `k8s/` ao estado anterior.

## Por que os gates não pegaram
{{GATES}}
