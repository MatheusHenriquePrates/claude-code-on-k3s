<p align="center">
  <a href="#-portugu%C3%AAs"><img src="https://img.shields.io/badge/-PT--BR-39d353?style=for-the-badge&labelColor=0d1117" alt="PT-BR"/></a>
  &nbsp;
  <a href="#-english"><img src="https://img.shields.io/badge/-EN-58a6ff?style=for-the-badge&labelColor=0d1117" alt="EN"/></a>
</p>

<p align="center">
  <img src="https://capsule-render.vercel.app/api?type=slice&color=0:0d1117,100:39d353&height=180&section=header&text=claude-code-on-k3s&fontSize=34&fontColor=ffffff&animation=fadeIn&fontAlignY=42&desc=template%20K8s%20pra%20frota%20de%20bots%20Claude%20Code&descAlignY=68&descSize=14" width="100%" />
</p>

<p align="center">
  <img src="https://readme-typing-svg.demolab.com/?lines=%24+matheus%40devops%3A~%24+claude-code-on-k3s;%24+um+namespace+por+bot%2C+um+Deployment+por+bot;%24+personalidade-as-code+via+ConfigMap;%24+boot.sh+reconstr%C3%B3i+o+system+prompt+todo+restart&font=Fira%20Code&size=18&pause=1200&color=39D353&center=true&vCenter=true&width=720&height=45" />
</p>

<a id="-português"></a>

## PT-BR

```bash
matheus@devops:~$ cat sobre.txt
```

Template Kubernetes pra rodar uma frota de bots [Claude Code](https://claude.com/claude-code) — **um bot por namespace, um Deployment por bot**, com workspace persistente, personalidade-as-code via ConfigMap, e um entrypoint `boot.sh` que reconstrói o system prompt a cada restart.

Pensado pro caso onde você quer múltiplas instances Claude Code long-lived (uma por canal Slack, uma por time, uma por integração) compartilhando um cluster sem compartilhar estado.

```bash
matheus@devops:~$ ls stack/
```

![Kubernetes](https://img.shields.io/badge/-Kubernetes-0d1117?style=for-the-badge&logo=kubernetes&logoColor=39d353) ![K3s](https://img.shields.io/badge/-K3s-0d1117?style=for-the-badge&logo=k3s&logoColor=39d353) ![Claude](https://img.shields.io/badge/-Claude-0d1117?style=for-the-badge&logo=anthropic&logoColor=39d353) ![Docker](https://img.shields.io/badge/-Docker-0d1117?style=for-the-badge&logo=docker&logoColor=39d353) ![Bash](https://img.shields.io/badge/-Bash-0d1117?style=for-the-badge&logo=gnubash&logoColor=39d353)

```bash
matheus@devops:~$ ls files/
```

```
manifests/
├── 00-namespace.yaml.tmpl              # claude-code-<bot>
├── 10-pvcs.yaml.tmpl                   # workspace persistente
├── 20-configmap-personality.yaml.tmpl  # SOUL.md + TOOLS.md
├── 30-deployment.yaml.tmpl             # pod com mounts + probes
└── 40-secret.example.yaml              # placeholders pros tokens
entrypoint/
├── boot.sh                              # regen do system prompt, depois launch
└── regen-system-prompt.sh               # concat SOUL+TOOLS atomicamente
examples/
├── soul-example.md                      # ponto de partida da personalidade
├── tools-example.md                     # ponto de partida da doc de tools
└── deploy-bot.sh                        # render + kubectl apply
docs/
├── architecture.md                      # o modelo de volume & namespace
├── multi-bot-setup.md                   # rodar >1 bot
└── troubleshooting.md                   # as falhas que você vai ter
```

Cada `.yaml.tmpl` usa placeholders estilo `envsubst` (`${BOT_NAME}`, `${WORKSPACE_SIZE}`, `${NODE_NAME}`, …). O `deploy-bot.sh` renderiza pra `manifests/generated/<bot>/` e dá `kubectl apply`.

```bash
matheus@devops:~$ ./quick-start.sh
```

```bash
git clone https://github.com/MatheusHenriquePrates/claude-code-on-k3s
cd claude-code-on-k3s

# Renderiza manifests pra um bot (não aplica)
./examples/deploy-bot.sh demo-bot

# Inspeciona o que foi gerado
ls manifests/generated/demo-bot/
cat manifests/generated/demo-bot/30-deployment.yaml

# Aplica quando estiver pronto
./examples/deploy-bot.sh demo-bot --apply

# Cria o Secret por-bot (você preenche os valores)
cp manifests/40-secret.example.yaml secret.demo-bot.yaml
$EDITOR secret.demo-bot.yaml   # ANTHROPIC_API_KEY etc.
kubectl apply -f secret.demo-bot.yaml

# Acompanha o bot subir
kubectl -n claude-code-demo-bot get pods -w
```

Adicionar bot 2, 3, 4 é os mesmos três comandos com nome diferente. Bots são independentes — namespace diferente, PV diferente, Secret diferente, ConfigMap diferente.

```bash
matheus@devops:~$ cat personalidade-as-code.txt
```

Claude Code tradicionalmente configura instruções por arquivos dentro do working directory. Isso funciona pra uma instance que você opera na mão, mas quebra quando você quer:

- Personalidade versionada em git (não vivendo no home dir de alguém no node)
- Múltiplos bots com personalidades diferentes compartilhando a mesma imagem
- Reverter mudança de personalidade ser `git revert` e não "SSH no node, acha o workspace, abre `system-prompt.txt`, cola a versão de ontem"

O padrão que esse template impõe:

1. **`SOUL.md` + `TOOLS.md` vivem num ConfigMap Kubernetes.** Declarados em `manifests/20-configmap-personality.yaml.tmpl`, ou seja, no seu git repo. Editar a personalidade é editar o arquivo e dar `kubectl apply`.
2. **O ConfigMap é montado read-only em `/personality`.** O bot lê a própria personalidade mas não consegue modificar acidentalmente.
3. **`boot.sh` reconstrói `system-prompt.txt` a partir de `/personality/*.md` a cada start do container.** Esse arquivo vive no workspace (persistente), então o CLI vê — mas é *sempre* um artefato derivado, nunca a source of truth.
4. **Pra mudar personalidade, edita o ConfigMap e reinicia o pod.** `kubectl -n <ns> rollout restart deploy/<bot>-claude-code`.

É isso que faz o `git revert` funcionar end-to-end. Sem o passo 3, o `system-prompt.txt` do workspace ia derivar do ConfigMap e você não saberia qual versão tava rodando.

```bash
matheus@devops:~$ cat volume-model.txt
```

Cada pod tem quatro mounts com lifetime muito diferente:

| Mount | Tipo | Persiste? | Por quê |
|---|---|---|---|
| `/home/claude/app/workspace` | PersistentVolume (Retain) | **Sim** | Memória de trabalho do bot |
| `/personality` | ConfigMap (RO) | Versionado em git | Source of truth da personalidade |
| `/home/claude/.claude` | emptyDir | Não | Estado local do CLI Claude Code |
| `/tmp` | emptyDir Memory | Não | tmpfs |

O PV usa `persistentVolumeReclaimPolicy: Retain`. Um `kubectl delete ns` desajeitado não apaga semanas de workspace — precisa de `delete pv` explícito + `rm` no node.

Veja [docs/architecture.md](docs/architecture.md) pro diagrama.

```bash
matheus@devops:~$ cat config-knobs.txt
```

`examples/deploy-bot.sh` expõe tudo via env var:

| Env var | Default | O quê |
|---|---|---|
| `BOT_NAME` | *(arg posicional obrigatório)* | Usado em namespace, PV, PVC, Deployment, Secret |
| `NODE_NAME` | `k3s-node-1` | Qual node hospeda o workspace local-path |
| `HOST_WORKSPACE_PATH` | `/opt/claude-code-bots` | Diretório pai no node |
| `WORKSPACE_SIZE` | `5Gi` | Tamanho do PV |
| `BOT_IMAGE` | `claude-code-bot:latest` | Imagem do container |
| `IMAGE_PULL_POLICY` | `IfNotPresent` | `Never` pra imagem local |
| `MEMORY_LIMIT` | `4Gi` | Limite de memória |
| `CPU_LIMIT` | `1000m` | Limite de CPU |
| `LIVENESS_PROCESS_PATTERN` | `node.*bridge.js` | Pattern `pgrep -f` pro liveness |

```bash
WORKSPACE_SIZE=20Gi MEMORY_LIMIT=8Gi NODE_NAME=k3s-big-node \
  ./examples/deploy-bot.sh heavy-bot --apply
```

```bash
matheus@devops:~$ cat build-bot-image.txt
```

Esse template não inclui Dockerfile porque a imagem do bot é sua. O que ele assume:

1. A imagem instala o [Claude Code](https://docs.claude.com/en/docs/claude-code) CLI como user `claude`.
2. O user `claude` existe com home em `/home/claude`.
3. O entrypoint ou CMD da imagem invoca `entrypoint/boot.sh`.
4. O processo principal do bot é o que o `boot.sh` dá `exec` no fim. Override via env `BOT_ENTRYPOINT_CMD`.

Exemplo mínimo:

```dockerfile
FROM node:20-bookworm

RUN useradd -m -s /bin/bash claude
USER claude
RUN npm install -g @anthropic/claude-code

USER root
COPY entrypoint/ /entrypoint/
RUN chmod +x /entrypoint/*.sh

COPY app/ /app/
ENV BOT_ENTRYPOINT_CMD="node /app/bridge.js"

USER claude
ENTRYPOINT ["/entrypoint/boot.sh"]
```

```bash
matheus@devops:~$ ./remove-bot.sh
```

```bash
BOT=demo-bot

# Só o workload (workspace fica):
kubectl delete ns claude-code-${BOT}

# Workload + workspace + dado em disco:
kubectl delete ns claude-code-${BOT}
kubectl delete pv cc-${BOT}-workspace
ssh <node> "sudo rm -rf /opt/claude-code-bots/${BOT}/workspace"
```

```bash
matheus@devops:~$ cat o-que-NAO-e.txt
```

- **Não é operator.** Não tem controller olhando CRD. Manifests estáticos aplicados na mão ou pelo CI.
- **Não é Helm chart.** A templatização é `envsubst`, deliberadamente.
- **Não é jeito de escalar um bot horizontalmente.** `replicas: 1` + `strategy: Recreate` deliberados — duas réplicas no mesmo workspace se corrompem.
- **Não é opinativo sobre seu bridge.** Telegram, Slack, WhatsApp, cron, MCP — agnóstico.

```bash
matheus@devops:~$ cat LICENSE
```

MIT. Veja [LICENSE](LICENSE).

```bash
matheus@devops:~$ contact
```

[![LinkedIn](https://img.shields.io/badge/-LinkedIn-0d1117?style=for-the-badge&logo=linkedin&logoColor=39d353)](https://www.linkedin.com/in/matheus-henrique-prates-586328234/)
[![Email](https://img.shields.io/badge/-Email-0d1117?style=for-the-badge&logo=gmail&logoColor=39d353)](mailto:mathues12398henrique@gmail.com)

```bash
matheus@devops:~$ _
```

---

<a id="-english"></a>

## EN

```bash
matheus@devops:~$ cat about.txt
```

A Kubernetes template for running a fleet of [Claude Code](https://claude.com/claude-code) bots — **one bot per namespace, one Deployment per bot**, with persistent workspace, personality-as-code via ConfigMap, and a `boot.sh` entrypoint that rebuilds the system prompt at every restart.

Designed for multiple long-lived Claude Code instances (one per Slack channel, team, or integration) sharing a cluster without sharing state.

```bash
matheus@devops:~$ ls stack/
```

![Kubernetes](https://img.shields.io/badge/-Kubernetes-0d1117?style=for-the-badge&logo=kubernetes&logoColor=39d353) ![K3s](https://img.shields.io/badge/-K3s-0d1117?style=for-the-badge&logo=k3s&logoColor=39d353) ![Claude](https://img.shields.io/badge/-Claude-0d1117?style=for-the-badge&logo=anthropic&logoColor=39d353) ![Docker](https://img.shields.io/badge/-Docker-0d1117?style=for-the-badge&logo=docker&logoColor=39d353) ![Bash](https://img.shields.io/badge/-Bash-0d1117?style=for-the-badge&logo=gnubash&logoColor=39d353)

```bash
matheus@devops:~$ ./quick-start.sh
```

```bash
git clone https://github.com/MatheusHenriquePrates/claude-code-on-k3s
cd claude-code-on-k3s

./examples/deploy-bot.sh demo-bot
./examples/deploy-bot.sh demo-bot --apply

cp manifests/40-secret.example.yaml secret.demo-bot.yaml
$EDITOR secret.demo-bot.yaml
kubectl apply -f secret.demo-bot.yaml

kubectl -n claude-code-demo-bot get pods -w
```

```bash
matheus@devops:~$ cat personality-as-code.txt
```

1. **`SOUL.md` + `TOOLS.md` live in a Kubernetes ConfigMap** — versioned in git.
2. **Mounted read-only at `/personality`.**
3. **`boot.sh` rebuilds `system-prompt.txt` from `/personality/*.md` on every container start.**
4. **Change personality: edit ConfigMap, restart pod.**

This is what makes `git revert` work end-to-end.

```bash
matheus@devops:~$ cat volume-model.txt
```

| Mount | Type | Persists? | Why |
|---|---|---|---|
| `/home/claude/app/workspace` | PersistentVolume (Retain) | **Yes** | Bot's working memory |
| `/personality` | ConfigMap (RO) | Versioned in git | Source of truth for personality |
| `/home/claude/.claude` | emptyDir | No | Claude Code CLI's local state |
| `/tmp` | emptyDir Memory | No | tmpfs |

```bash
matheus@devops:~$ cat what-this-is-NOT.txt
```

- **Not an operator.** No controller watching CRDs.
- **Not a Helm chart.** Templating is `envsubst`, deliberately.
- **Not a way to scale one bot horizontally.** `replicas: 1`, `strategy: Recreate`.
- **Not opinionated about your bridge.**

```bash
matheus@devops:~$ cat LICENSE
```

MIT. See [LICENSE](LICENSE).

```bash
matheus@devops:~$ contact
```

[![LinkedIn](https://img.shields.io/badge/-LinkedIn-0d1117?style=for-the-badge&logo=linkedin&logoColor=39d353)](https://www.linkedin.com/in/matheus-henrique-prates-586328234/) [![Email](https://img.shields.io/badge/-Email-0d1117?style=for-the-badge&logo=gmail&logoColor=39d353)](mailto:mathues12398henrique@gmail.com)

```bash
matheus@devops:~$ _
```

<p align="center">
  <img src="https://capsule-render.vercel.app/api?type=waving&color=0:39d353,100:0d1117&height=120&section=footer" width="100%" />
</p>
