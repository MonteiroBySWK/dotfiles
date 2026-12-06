# Homelab — runtime canônico (setup pessoal)

O homelab é a extensão correta do nosso corpo para rodar containers. Ele é o runtime padrão dos meus projetos; a máquina local é apenas editor/agente.

## Regras

- **Não subir nada de longa duração na máquina local**: backend, frontend, Postgres, MinIO/LocalStack, MailHog, observabilidade ou qualquer container de serviço.
- Operar os ambientes por **SSH no homelab** (`ssh homelab`; confirmar o host/alias do projeto).
- Builds, testes de integração, migrations e smoke rodam no **homelab ou no CI** — não na máquina local.
- Se uma instrução antiga do projeto (incluindo `AGENTS.md`/`dev.py`) mandar subir localmente, **não execute**: pare e confirme que é uma exceção explícita.
- Acesso externo via **Tailscale** (pessoal). Cloudflare Tunnel fica só como break-glass (SSH). Não expor Postgres, actuator ou portas de debug publicamente.
- Segredos ficam no homelab (`.env` com permissão restrita) ou no cofre definido; nunca no repositório.
- **Produção não é o homelab**: operações no host de produção seguem o runbook do projeto e exigem confirmação antes de qualquer escrita.
- Se o homelab estiver indisponível, **não cair para o runtime local como fallback**: pare e avise.
- Fluxo concreto de sync/deploy do Arbitrium (bundles, portas, túnel, backup): ver `HOMELAB_WORKFLOW.md`.

## Rodar testes com Testcontainers no homelab

`hl run` não monta o socket do Docker nem aceita `--group-add`/`--network`, então IT com Testcontainers
(`PostgreSQLContainer`, `*IT.java`) precisa do `docker --context homelab run` direto:

```bash
rsync -a --delete --exclude '.git' "$PWD/" homelab:/home/monteiro/hl/<projeto>/
docker --context homelab run --rm --network host \
  -v /home/monteiro/hl/<projeto>:/app -w /app -u "$(id -u):$(id -g)" --group-add "$(ssh homelab 'stat -c %g /var/run/docker.sock')" \
  -e HOME=/tmp -e TESTCONTAINERS_RYUK_DISABLED=true \
  -v /home/monteiro/hl/m2:/m2 -v /var/run/docker.sock:/var/run/docker.sock \
  maven:<versao>-eclipse-temurin-<jdk> mvn -B -Dmaven.repo.local=/m2 test -Dtest="<Classe>IT"
```

Por que cada flag: `--group-add <gid do docker.sock>` dá acesso ao socket; `TESTCONTAINERS_RYUK_DISABLED=true`
porque o Ryuk sobe na bridge e não é alcançável de dentro do container de build (erra `Could not connect to
Ryuk at 172.17.0.1`); `--network host` deixa o build alcançar os containers publicados. A imagem Maven
precisa do **mesmo JDK do `java.version` do pom** (hoje o saq-admin-service exige release 25, então
`maven:3.10-eclipse-temurin-25`). Cache do `.m2` em `/home/monteiro/hl/m2` evita redownload a cada run.
