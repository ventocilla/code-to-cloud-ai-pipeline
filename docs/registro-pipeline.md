# Registro da pipeline

Registro do que foi executado na pipeline do GitHub Actions. A regra está em [`pipeline.md`](pipeline.md); aqui fica a evidência de que ela funcionou. Horários em UTC.

## O que foi exercitado

| Caminho | Data | Evidência |
|---|---|---|
| CI e primeira entrega, sem imagem nova | 2026-12-19 | [PR #1](https://github.com/ventocilla/code-to-cloud-ai-pipeline/pull/1), [run 50443528731](https://github.com/ventocilla/code-to-cloud-ai-pipeline/actions/runs/50443528731) |
| GATE-004 bloqueando imagem alterada sem versão nova | 2026-12-19 | [PR #3](https://github.com/ventocilla/code-to-cloud-ai-pipeline/pull/3) |
| GATE-005 bloqueando manifesto com versão divergente | 2026-12-19 | [PR #5](https://github.com/ventocilla/code-to-cloud-ai-pipeline/pull/5) |
| Publicação da `0.2.0`, migration e rollout | 2026-12-19 | [PR #6](https://github.com/ventocilla/code-to-cloud-ai-pipeline/pull/6), [run 50523931146](https://github.com/ventocilla/code-to-cloud-ai-pipeline/actions/runs/50523931146) |
| Rollback para a `0.1.0` | 2026-12-19 | [run 50545446304](https://github.com/ventocilla/code-to-cloud-ai-pipeline/actions/runs/50545446304) |
| Retorno à `0.2.0` por disparo manual, sem publicar | 2026-12-19 | [run 50546697836](https://github.com/ventocilla/code-to-cloud-ai-pipeline/actions/runs/50546697836) |
| Publicação da `0.3.0` pelo CI e entrega em seguida | 2026-12-20 | [PR #11](https://github.com/ventocilla/code-to-cloud-ai-pipeline/pull/11), [CI 50576618414](https://github.com/ventocilla/code-to-cloud-ai-pipeline/actions/runs/50576618414), [Entrega 50576737028](https://github.com/ventocilla/code-to-cloud-ai-pipeline/actions/runs/50576737028) |

## Falha encontrada: verificação do deploy (REQ-002)

- **Sintoma:** na entrega da `0.2.0`, o último step falhou com o deploy correto.
- **Causa:** a consulta rodava logo após o rollout e contava os pods antigos, ainda em término, com a imagem `0.1.0`.
- **Por que só apareceu aí:** até então nenhuma entrega tinha trocado a imagem.
- **Correção:** ignorar pods com `deletionTimestamp` ([PR #7](https://github.com/ventocilla/code-to-cloud-ai-pipeline/pull/7)). O rollback, que troca os pods, passou depois dela.

## Decisões tomadas na implementação

- A credencial do cluster é um token permanente de um ServiceAccount restrito ao namespace, porque o AKS limita o token temporário a 24 h. A rotação é manual, a cada 90 dias.
- No rollback a migration não é reaplicada: a imagem antiga não conhece revisões mais novas do banco.
- Hadolint e kubeconform rodam pela imagem oficial presa por digest, sem action de terceiro.

## O que ainda não foi exercitado

- GATE-001 (testes), GATE-002 (lint) e GATE-003 (manifestos) só foram vistos passando, nunca bloqueando.
- Uma migration que altere o schema. A da `0.2.0` não tinha mudança para aplicar.
- Falha de migration impedindo a atualização da aplicação.
