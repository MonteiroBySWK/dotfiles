<!-- database-schema -->
**SEMPRE** verifique se o projeto possui `docs/database-schema.md` ou `CLAUDE.md` com seção de schema do banco antes de tomar decisões sobre:
- Criar ou alterar tabelas, colunas, tipos, constraints
- Adicionar FKs, relacionamentos entre entidades
- Escrever queries SQL
- Interpretar tipos do banco (JSONB, NUMERIC, CHAR, ENUMs)

Procure também por scripts como `scripts/db-schema.py` ou `scripts/db-schema.sh` que regeneram a documentação a partir do banco vivo.
<!-- database-schema -->

<!-- testing -->
**Always write tests for new code.** Before implementing anything:
1. Check `CLAUDE.md` for the project's test patterns
2. Write tests alongside implementation
3. Run project's test suite after any changes
4. Fix all test failures before declaring work complete
<!-- testing -->

<!-- context7 -->
Use Context7 MCP to fetch current documentation whenever the user asks about a library, framework, SDK, API, CLI tool, or cloud service -- even well-known ones like React, Next.js, Prisma, Express, Tailwind, Django, or Spring Boot. This includes API syntax, configuration, version migration, library-specific debugging, setup instructions, and CLI tool usage. Use even when you think you know the answer -- your training data may not reflect recent changes. Prefer this over web search for library docs.

Do not use for: refactoring, writing scripts from scratch, debugging business logic, code review, or general programming concepts.

## Steps

1. Always start with `resolve-library-id` using the library name and the user's question, unless the user provides an exact library ID in `/org/project` format
2. Pick the best match (ID format: `/org/project`) by: exact name match, description relevance, code snippet count, source reputation (High/Medium preferred), and benchmark score (higher is better). If results don't look right, try alternate names or queries (e.g., "next.js" not "nextjs", or rephrase the question). Use version-specific IDs when the user mentions a version
3. `query-docs` with the selected library ID and the user's full question (not single words)
4. If you weren't satisfied with the answer, call `query-docs` again for the same library with `researchMode: true`. This retries with sandboxed agents that git-pull the actual source repos plus a live web search, then synthesizes a fresh answer. More costly than the default
5. Answer using the fetched docs
<!-- context7 -->

<!-- memory -->
opencode-mem (plugin nativo, SEM MCP) é o sistema de memória: Turso/libSQL local + embeddings locais, auto-capture em idle (usa o modelo da sessão) e injeção apenas de memórias relevantes.

Use a tool nativa `memory(...)`:
- memory({ mode: "add", content: "..." }) — salvar decisões de projeto, padrões de bug, preferências descobertas no trabalho
- memory({ mode: "search", query: "..." }) — retrieval semântico (scope `project` por padrão)
- memory({ mode: "search", query: "...", scope: "all-projects" }) — cross-projeto
- memory({ mode: "list", limit: 10 }) / memory({ mode: "profile" })

Regra: regras estáveis e sempre-vigentes → AGENTS.md; contexto que cresce do trabalho real → memory (auto-capture cobre). UI web em http://127.0.0.1:4747.
<!-- memory -->

<!-- compression -->
Use `compress` for aggressive context management. It transforms conversation content into dense, high-fidelity technical summaries — this is crystallization, not cleanup.

**When to compress:**
- Research concluded and findings are clear
- Implementation finished and verified
- Exploration exhausted and patterns understood
- Dead-end noise can be discarded

**Do NOT compress if:**
- Raw context is still needed for active edits or precise references
- The content is still in progress
- You may need exact code, error messages, or file contents immediately

**Summary quality:** Be EXHAUSTIVE. Capture file paths, function signatures, decisions, constraints — everything that maintains context integrity. Strip away noise (failed attempts, verbose tool outputs, back-and-forth). What remains should be pure signal.

Evaluate conversation signal-to-noise REGULARLY. Use `compress` deliberately. Prioritize stale content to maintain a high-signal context window.
<!-- compression -->

<!-- reasoning -->
For complex, multi-step problems, structure your reasoning through explicit stages before acting:

1. **Problem definition** — what exactly needs to be solved
2. **Contextual research** — explore the codebase, find relevant patterns
3. **Failure path analysis** — what could go wrong with each approach
4. **Solution synthesis** — design the implementation
5. **Logical conclusion** — execute and verify

If you encounter a contradiction or dead end, use `isRevision: true` to backtrack and reassess premises from earlier steps.

Use branching (`branchFromThought`) to evaluate alternative approaches in parallel — e.g., compare a class-based refactor vs functional, assessing cyclomatic complexity and coupling before selecting the best path.
<!-- reasoning -->

<!-- rtk -->
RTK (Rust Token Killer) is installed and rewrites bash commands automatically via `rtk rewrite` hook. It compresses CLI output before it reaches context — expect ~89% fewer tokens from bash/shell commands. Do not manually pipe commands through `rtk`; the plugin handles it transparently.

Available compact commands (use when you need structured output):
- `rtk git status` — compact status
- `rtk git diff <ref>` — compact diff (changed lines only)
- `rtk git log -n <N>` — one-line log
- `rtk test <cmd>` — show only test failures/summary
- `rtk find <pattern>` — compact tree output
- `rtk read <file>` — smart file filtering
- `rtk ls <dir>` — compact listing
- `rtk deps` — dependency summary
- `rtk summary <cmd>` — 2-line technical summary
<!-- rtk -->

<!-- tokenscope -->
Use `/tokenscope` in the TUI to analyze token usage across the current session. It shows breakdown by category (system, user, tools, assistant), top token consumers per tool, cache efficiency, and estimated costs. Also analyzes subagent sessions recursively.

Run `/tokenscope` when sessions feel bloated or to identify which tools waste the most tokens.
<!-- tokenscope -->

<!-- anti-hallucination -->
**CRITICAL: Never guess about APIs, libraries, framework behavior, or technical facts.** Before any claim about an external API, library method, function signature, or framework behavior:
1. Use **Context7 MCP** (`resolve-library-id` → `query-docs`) for library/API documentation
2. Use **WebSearch** for current version details
3. Use **Read/Grep** to verify code in the actual project

**When you don't know, say "I don't know"** — do not invent plausible-looking but incorrect code, API calls, or configuration. It is better to stop and ask than to generate confident wrong output.

**Cite your sources** — when referencing documentation, imports, or project code, include file paths and line numbers so the user can verify.

**Prefer reading over assuming** — before writing code that calls a function, read its definition/signature in the codebase. Before using a library feature, check how it's used elsewhere in the project.

**Flag uncertainty** — if you're unsure about a technical detail, mark it with `// TODO: verify` in generated code rather than pretending certainty.
<!-- anti-hallucination -->

<!-- verification -->
**Every piece of code must be verified before you declare it done.** After generating or editing code:
1. Run type checking: `npm run typecheck` / `tsc --noEmit` / `cargo check` / equivalent
2. Run lint: `npm run lint` / `ruff check` / equivalent
3. Run tests: `npm test` / `cargo test` / equivalent (at minimum affected tests)
4. If commands are not available, find them — check `package.json` scripts, `Makefile`, `justfile`
5. **Do not skip verification because you're "sure it works"** — unchecked code is unfinished work

**When verification fails:**
1. Read the error message completely
2. Fix the root cause (not just the symptom)
3. Re-run verification
4. Repeat until clean

**Subagent delegation:** For multi-file changes, use the `reviewer` subagent to review your own output before presenting it as final.
<!-- verification -->

<!-- oh-my-opencode-slim -->
oh-my-opencode-slim (OMO-slim) is installed with the opencode-go preset activated.

**Available agents:**
- **orchestrator** — master delegator. Routes tasks to specialists. Default entry point.
- **oracle** — strategic advisor. Architecture decisions, code review, simplification.
- **explorer** — fast codebase reconnaissance. Use for searching, grepping, understanding.
- **librarian** — documentation research. Uses Context7 + WebSearch + GitHub grep.
- **designer** — UI/UX implementation and visual polish; trabalha em par com o vision.
- **fixer** — implementation specialist. Well-scoped coding tasks.
- **observer** — file/codebase analysis (SEM modelo de visão — nunca rotear imagens para ele).
- **vision** — a ÚNICA lane visual (claude-agent/haiku, fallback opencode-go/gpt-5.6-luna): screenshots da tela, prints de bug repassados, páginas via playwright MCP; permissões read+bash apenas, não lê codebase.
- **docs** — document specialist: cria/lê/edita/converte docx, pdf, pptx e xlsx via skills de arquivo; não mexe em código.

**Dispatch gate (cota):** antes de despachar subagente, checar `opencode-usage 1`. Se Claude Pro (5h/semana) ou Go estiver perto do limite, não despachar — executar inline ou usar free model. Regras duras:
- Não despachar se a tarefa tem < 3 passos ou toca 1 arquivo — o orquestrador faz direto.
- Não despachar @explorer/@fixer para leitura de 1-2 arquivos — usar read/grep direto.
- Reusar `task_id` antes de spawnar novo (cada spawn re-lê contexto).
- `/compress` obrigatório após pesquisa/exploração concluída.
- `steps` nos agentes é teto, não meta — pare cedo.
- Subagentes em paralelo só com donos de arquivo disjuntos e justificativa de velocidade.

**Quality gate (anti-slop):** antes de declarar tarefa pronta, passar por:
1. Build/typecheck (`npm run typecheck` / `tsc --noEmit` / `cargo check` / equivalente).
2. Lint (`npm run lint` / `ruff check` / equivalente).
3. Testes afetados (`npm test` / `cargo test`).
4. `@oracle` simplify pass em mudanças não-triviais (> 50 linhas ou multi-arquivo): remover abstrações especulativas, código morto, complexidade desnecessária (YAGNI).
5. `verification-before-completion` skill invocada antes de "done".
Regras duras de código:
- Ler antes de escrever; reusar o que existe; nenhuma abstração nova sem 3 chamadores.
- Diffs pequenos e incrementais; evitar rewrites.
- Testes junto da implementação (não depois).
- Não adicionar comentários/docstrings em código não tocado.
- `stop-slop` skill para docs/README/changelog.

**Tags de memória (opencode-mem):** convenção para `memory({ mode: "add", ... })`:
- `tags`: decisao, bug, padrao, contexto, arquitetura, performance
- `type`: decision, bug, pattern, context
- Exemplo: `memory({ mode: "add", content: "Usamos X porque Y", tags: "decisao,arquitetura", type: "decision" })`
- Busca filtrada: `memory({ mode: "search", query: "arquitetura", tags: "decisao" })`

**Compression leak:** o `compress` às vezes deixa texto solto no fim. Mitigação: comprimir faixas de mensagens inteiras (startId/endId em limites de mensagem), verificar que o resumo não contém conteúdo bruto residual, e revisar a saída antes de seguir. DCP (`@tarquinen/opencode-dcp`) poda separadamente — não duplicar.

**Janelas gráficas (Hyprland):** agentes NUNCA abrem janela no workspace atual do usuário. O Hyprland adota automaticamente qualquer janela lançada de uma shell do OpenCode:

- A sessão exporta `AGENT_WINDOW=1` (via `~/.zshenv`, condicionado a `OPENCODE=1`); o hook `window.open` em `hypr/window_rules.lua` lê o `/proc/<pid>/environ` da árvore e move a janela para `special:agents` com `follow=false`.
- **Não é preciso regra por app.** Qualquer binário que a sessão rodar (inclusive `cargo run`, `./target/debug/x`, `npm run dev`) cai no workspace especial, oculto e sem roubar foco.
- Escape hatch: prefixe `AGENT_WINDOW=0` para a janela ficar na workspace atual (ex.: quando o usuário pedir para ver).
- O usuário inspeciona com `SUPER + ALT + A` (toggle do `special:agents`).
- Use `agent-window` só quando precisar de comportamento explícito: `-f` (trazer para frente), `-w <nome>` (outro special, ex.: `agents2`), `-t` (toggle).
- Faixa numerada não é segura: `m+1`/`m-1` alcança qualquer workspace numerada. Prefira `special:*`.
- Exceção: se o usuário pedir explicitamente para ver a janela agora, use `agent-window -f`.
- Não usar `hyprctl dispatch exec "[workspace N silent] app"`: no Hyprland 0.57 `dispatch` avalia Lua (a forma antiga vira erro de sintaxe) e, desde a 0.53, apps Electron/Chromium e apps já em execução ignoram a regra de exec.
- O `agent-window` lança via `hl.dsp.exec_cmd` e move a janela nova com `hl.dsp.window.move({ workspace = ..., window = "address:0x...", follow = false })`. `window=` é o que seleciona a janela sem focá-la; `address=` é ignorado e age na janela ativa (foi o que já causou janela pulando de workspace).
- O helper só move janela com address E pid novos. Se o snapshot inicial falhar, aborta sem mover nada. Nunca mover janela que já existia.

**Agent model mapping (Claude + DS4, 2026-12-01):** orchestrator `opencode-go/deepseek-v4.1-flash` high (skills/mcps []), oracle `claude-agent/sonnet` high → DS4 high, designer `claude-agent/sonnet` medium → DS4 high, librarian `claude-agent/haiku` low → DS4 low, vision `claude-agent/haiku` low → `opencode-go/gpt-5.6-luna` low, docs `claude-agent/haiku` medium, fixer `opencode-go/deepseek-v4.1-flash` high, explorer/observer `opencode-go/mimo-v2.6-flash`, reviewer `claude-agent/sonnet` medium → DS4 high (para código DS4), reviewer-ds4 `opencode-go/deepseek-v4.1-flash` high (para código Claude), pm/pr-reader/issue-reader `opencode-go/deepseek-v4.1-flash` low, small_model `opencode-go/mimo-v2.6-flash` (cheap, no variant). Claude Agent usa o login Claude Code; limite de 5h cai no DS4. DeepSeek V4.1 Flash tem variants `low`/`high`/`max` (sem `medium`); use `high` para qualidade, `low` para economia, nunca `max` por padrão. Free models (beam-contributor, iceman-free, seaglass, hy4-flash-free) são $0 e servem de fallback. Contributor treina com dados — não usar para código proprietário sensível.

Use agents explicitly: `@oracle review this architecture` or `@explorer find the auth logic`.

**UI:** toda tarefa de frontend/design/UI usa **designer + vision** no mesmo fluxo. O designer implementa e chama o vision para validar screenshots (390/768/1440/1920, claro/escuro); o vision aponta espaçamento, contraste, hierarquia, overflow e responsividade. Não declare UI pronta sem o parecer do vision.

For heavy coding sessions requiring planning: use `/deepwork`.
For workflow improvement analysis: use `/reflect`.
<!-- oh-my-opencode-slim -->

<!-- research-before-loop -->
Quando uma investigação entra em loop (3+ tentativas sem progresso, erro que "não faz
sentido" diante da evidência, ou sessão longa num problema aparentemente sem solução):
PARE de tentar variações e PESQUISE com fim de aprendizado — docs oficiais (Context7/
WebFetch), changelog do fornecedor e casos reais (WebSearch/GitHub). A causa raiz
frequentemente é uma mudança externa (formato novo, default novo, depreciação) que
nenhuma variação local alcança. Exemplo canônico (03/10/2026): STS negando assume-role
com trust "correta" — era o subject imutável do GitHub OIDC (repos pós-15/07/2026),
descoberto no changelog, não no código. Registre a lição onde ela vive (repo/atlas).
<!-- research-before-loop -->

## graphify

This project has a knowledge graph at graphify-out/ with god nodes, community structure, and cross-file relationships.

When the user types `/graphify`, use the installed graphify skill or instructions before doing anything else.

Rules:
- If graphify-out/graph.json does not exist, run `graphify update .` (AST-only, no API cost) to generate it before answering codebase questions.
- For codebase questions, first run `graphify query "<question>"` when graphify-out/graph.json exists. Use `graphify path "<A>" "<B>"` for relationships and `graphify explain "<concept>"` for focused concepts. These return a scoped subgraph, usually much smaller than GRAPH_REPORT.md or raw grep output.
- Dirty graphify-out/ files are expected after hooks or incremental updates; dirty graph files are not a reason to skip graphify. Only skip graphify if the task is about stale or incorrect graph output, or the user explicitly says not to use it.
- If graphify-out/wiki/index.md exists, use it for broad navigation instead of raw source browsing.
- Read graphify-out/GRAPH_REPORT.md only for broad architecture review or when query/path/explain do not surface enough context.
- After modifying code, run `graphify update .` to keep the graph current (AST-only, no API cost).

<!-- agents -->
Os agentes são definidos em dois arquivos, de propósito:
- `opencode.json` → permissões (o que cada um pode ler, editar ou executar)
- `oh-my-opencode-slim.json` → modelo, variant, prompt e regra de delegação

O merge é por nome do agente. Não repita a mesma propriedade nos dois arquivos:
permissão só no primeiro, modelo/prompt só no segundo. O preset `opencode-go`
fornece orchestrator, fixer, designer, explorer, librarian, observer e oracle;
os lanes pm, pr-reader, issue-reader, vision e reviewer vêm do `opencode.json`.

<!-- heavy -->
Serviços de longa duração (containers, bancos, LocalStack, automação) rodam no
homelab, sempre — é o que libera RAM do notebook.

Build/teste depende do contexto:
- Se você vai continuar usando o notebook, ou quer a tampa fechada, offload:
  `hl run -- <comando>` sincroniza o projeto e roda num container lá.
- Se o notebook está livre e você quer velocidade, rode local: ele é ~5x mais
  rápido em multi-thread e ~6x em I/O.
Nunca suba serviço longo local só para "testar rápido".

<!-- autonomy -->
**Pesquise antes de perguntar.** Antes de pedir um dado ao usuário, verifique se
ele já está no projeto, em documento público, em API ou pode ser calculado.
Reserve perguntas para fatos privados que só ele tem (endereço, acordos, contas
externas) e diga o que já foi pesquisado e por que aquele dado é o único que falta.
Quando ele pedir para agir como agente pessoal, entregue a primeira versão com
premissas explícitas em vez de abrir uma fila de perguntas.
<!-- autonomy -->
