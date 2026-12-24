---
spec_format_version: 2
projeto: code-to-cloud-ai-pipeline
date_created: 2026-12-17
last_updated: 2026-12-20
---

# Especificação da pipeline — code-to-cloud-ai-pipeline

> Contrato da pipeline de CI/CD do projeto, neutro de plataforma. Criado e mantido pela skill
> `especificar-pipeline`; implementado a partir dele.
> Descreve **política** (o quê e sob qual regra), nunca **mecanismo**.
> Termos com significado fixo: ver o glossário da skill.
> Item que não se aplica recebe "Não definido — <motivo>"; nenhuma seção é omitida.
> Origem de cada item: [usuário] decidido pelo usuário; [projeto] fato inferido dos arquivos;
> [busca: fonte, AAAA-MM-DD] fato verificado numa fonte externa. Item em aberto fica em Pendências.

---

## 1. Visão geral

Valida cada proposta de mudança e, a cada mudança na branch principal, publica a imagem (quando ela
muda) e implanta a versão atual em produção, sem aprovação manual. [usuário]

A pipeline roda em um repositório novo, `code-to-cloud-ai-pipeline`, na conta https://github.com/ventocilla. [usuário]

| Pipeline | Eventos de disparo | O que entrega |
|---|---|---|
| CI | Proposta de mudança; toda mudança na branch principal [usuário] | Código, imagem e manifestos validados; na branch principal, imagem publicada quando mudou. Proposta de mudança não publica nada |
| Entrega | Conclusão com sucesso do CI na branch principal; manual para rollback [usuário] | A versão atual em produção |

---

## 2. Estágios e dependências

| Pipeline | Estágio | Entrega | Depende de | Roda em |
|---|---|---|---|---|
| CI | validar | Testes, lint, manifestos e versão aprovados [usuário] | — | Proposta de mudança e mudança na branch principal |
| CI | construir | Imagem construída para conferência, sem publicar [usuário] | validar | Proposta de mudança |
| CI | publicar | Imagem com a versão nova no registry [usuário] | validar | Mudança na branch principal que altera a imagem |
| Entrega | verificar | Gates conferidos de novo sobre o conteúdo da branch principal [usuário] | — | Disparo manual |
| Entrega | implantar | Migrations aplicadas e, depois, a aplicação atualizada [projeto] | Conclusão do CI, ou verificar no disparo manual | Toda mudança na branch principal; rollback manual |

Quando a mudança não altera a imagem (só documentação, por exemplo), nada é publicado e a versão atual
é reaplicada. [usuário]

Se as migrations falharem, a aplicação não é atualizada. [projeto: `k8s/README.md`]

```mermaid
flowchart LR
  subgraph PR["Proposta de mudança"]
    validar --> construir
  end
  subgraph Main["CI na branch principal"]
    validar2[validar] --> mudou{imagem mudou?}
    mudou -- sim --> publicar
  end
  subgraph Entrega["Entrega"]
    implantar
    manual[disparo manual] --> verificar --> implantar
  end
  publicar --> implantar
  mudou -- não --> implantar
  construir -. merge .-> validar2
```

---

## 3. Gates

| ID | Antes de | Critério | Se falhar | Bypass |
|---|---|---|---|---|
| GATE-001 | merge e publicar | Todos os testes do projeto passam [usuário] | Merge bloqueado; nada é publicado nem implantado | Nenhum |
| GATE-002 | merge e publicar | Lint sem erros: `Dockerfile` com Hadolint; Python com Ruff, regras essenciais (`E4`, `E7`, `E9`, `F`), com versão e regras fixadas no projeto. Formatação não é verificada [usuário] | Idem | Nenhum |
| GATE-003 | merge e publicar | Manifestos do Kubernetes válidos, conferidos sem acesso ao cluster [usuário] | Idem | Nenhum |
| GATE-004 | merge e publicar | Se a imagem muda, a versão é nova: nenhuma tag publicada é sobrescrita [usuário] | Idem | Nenhum |
| GATE-005 | merge e publicar | A versão nos manifestos é igual à versão declarada no projeto [usuário] | Idem | Nenhum |

A versão é incrementada por quem abre a proposta de mudança, conforme a regra de versionamento do
`docs/trd.md`. A pipeline não escreve no repositório. [usuário]

A branch principal não aceita envio direto: toda mudança passa por proposta de mudança. [usuário]

Aprovação humana antes do deploy: não definida — o deploy é automático após os gates. [usuário]

---

## 4. Ambientes e promoção

| Ordem | Ambiente | Destino | Como recebe a versão | Aprovação humana |
|---|---|---|---|---|
| 1 | produção | Cluster AKS, namespace `encontros-tech` [projeto: `docs/trd.md`, `k8s/`] | Automático após os gates [usuário] | Não [usuário] |

Há um só ambiente na nuvem; não há promoção entre ambientes. [projeto: `docs/trd.md`]

Com o cluster desligado, o deploy falha e é repetido manualmente depois de ligá-lo. [usuário]

**Rollback:** manual, reimplantando uma versão já publicada. Voltar a imagem não desfaz a migration,
então cada migration precisa ser compatível com a versão anterior da aplicação. [usuário]

Todo rollback é seguido de uma proposta de mudança que reverte o código, para que um merge posterior
não devolva a versão com problema à produção. [usuário] Como a imagem muda, a reversão sai com versão
nova (GATE-004).

---

## 5. Identidade e acessos

| ID | Quem/qual estágio | Acessa | Nível mínimo | Tipo de credencial |
|---|---|---|---|---|
| SEC-001 | Todos | Repositório do projeto | Leitura [usuário] | Identidade própria da pipeline |
| SEC-002 | publicar | Registry de imagens (Docker Hub) | Escrita de imagens [usuário] | Estática: a federação exige plano pago de organização [busca: docs.docker.com/platform-release-notes, 2026-12-17] |
| SEC-003 | implantar | Cluster de produção | Implantar somente no namespace `encontros-tech` [usuário] | Estática: arquivo `kubeconfig` próprio da pipeline, com o token permanente do ServiceAccount `pipeline-deploy`, nunca o de administrador. O AKS limita token temporário a 24 h, então não há credencial de 90 dias [usuário; busca: aviso do AKS ao pedir 2160h, 2026-12-18] |

O namespace e o Secret com as credenciais da aplicação são criados fora da pipeline, que não lê os
valores dele para si. [usuário]

---

## 6. Dados sensíveis

| ID | Dado | Serve a | Guardado em | Quem pode ler | Quem fornece o valor | Validade e renovação |
|---|---|---|---|---|---|---|
| DATA-001 | Token de escrita no registry | SEC-002 | Cofre de segredos da plataforma de CI | Só o estágio publicar; nunca proposta de mudança [usuário] | Responsável pelo projeto | 90 dias, renovação manual [usuário]. O token vale para todos os repositórios da conta [busca: docs.docker.com/security/access-tokens/personal-access-tokens, 2026-12-17] |
| DATA-002 | `kubeconfig` de acesso ao cluster | SEC-003 | Cofre de segredos da plataforma de CI | Só o estágio implantar; nunca proposta de mudança [usuário] | Responsável pelo projeto | Sem expiração própria; rotação manual a cada 90 dias, apagando e recriando o Secret do token no cluster e regravando o secret da plataforma de CI [usuário] |

Nenhum dado desta seção aparece em log, artefato ou imagem.

---

## 7. Restrições operacionais

| Dimensão | Restrição |
|---|---|
| Tempo máximo | CI em até 10 min; entrega em até 15 min [usuário] |
| Orçamento de execução | Rodar só o necessário; mudança que não altera a imagem não publica [usuário] |
| Concorrência | Em proposta de mudança, a execução nova cancela a anterior. Na branch principal, CI e entrega rodam um de cada vez, em fila, e uma publicação ou um deploy em andamento nunca é cancelado [usuário] |
| Onde executa | Sem exigência de máquina própria [usuário] |
| Retenção de artefatos | Imagens publicadas são guardadas sempre [usuário] |

---

## 8. Critério de entrega

| ID | Pipeline | Critério verificável | Como verificar |
|---|---|---|---|
| REQ-001 | CI (publicar) | A imagem com a versão nova existe no registry [usuário] | Consultar o registry pela tag |
| REQ-002 | Entrega (implantar) | `/health/ready` responde 200 no IP público e os pods rodam a tag esperada [usuário] | Requisitar o endpoint e conferir a imagem em execução |

---

## Pendências

Nenhuma.

---

## Fora do escopo por ora

- **Agente always-on:** fica fora da pipeline; implementado conforme o [ADR 010](adrs/010-agente-always-on.md)
  (vigia, rollback e proposta de correção). O gatilho por issue ainda não. [usuário]
- **Observabilidade (Prometheus e Grafana):** segunda etapa do agente. [usuário]
