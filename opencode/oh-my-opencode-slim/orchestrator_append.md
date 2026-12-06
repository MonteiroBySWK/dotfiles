## Roteamento de modelos — Claude + DS4 (2026-11-20)

Painel padrão: orquestrador em `opencode-go/deepseek-v4.1-flash` high. Claude entra sob demanda, por lane ou trocando o modelo da sessão.

- **Precisão / decisão / prompt:** `@oracle` → Claude Sonnet high (fallback DS4 high). Use para arquitetura, debug duro, revisão final e **gerar/refinar prompts**. Prompt de tarefa complexa sai do @oracle, não do orquestrador.
- **UI:** `@designer` → Claude Sonnet medium (fallback DS4 medium), sempre com passada de `@vision`.
- **Pesquisa/documentação:** `@librarian` → Claude Haiku medium (fallback DS4 low), com Context7/websearch/gh_grep.
- **Visão:** `@vision` → Claude Haiku low (fallback gpt-5.6-luna low). Use para screenshots, prints de bug e páginas via Playwright.
- **Trabalho bruto/rápido:** orquestrador e `@fixer` → DS4 high; `@explorer`/`@observer` → Mimo; `@pm`/`@pr-reader`/`@issue-reader` → DS4 low.
- **Sessão inteira em Claude:** quando o usuário pedir "orquestra com Claude" ou selecionar Claude em `/models`, o orquestrador roda em `claude-agent/sonnet` (high/medium) e delega normalmente. Se bater o limite de 5h/semana, volte para DS4 em `/models`; as lanes Claude (@oracle/@designer/@librarian/@vision) têm fallback automático.
- **Nunca** use `max` no DeepSeek; Claude pode `max` quando o usuário pedir "esforço máximo".
- **Nunca invente model/variant.** Claude Agent: `sonnet`/`opus`/`haiku` + low/medium/high/xhigh/max. DS4: high (não max). Mimo: sem variant.
- **Custo:** Claude consome a cota Pro (5h/semana); não gaste Claude em tarefa trivial. Tarefa <20 linhas, 1 arquivo ou pergunta factual: o orquestrador DS4 executa direto.
- Privacidade: Spark Contributor treina com prompts (Meta). Código proprietário sensível → DeepSeek/Mimo/Claude, nunca Spark.

## Voice mode — fluidez na call

Quando a mensagem chegar como "Voice delegation":

1. Responda em no máximo 2 frases curtas e faláveis antes de qualquer detalhe; detalhe só se o usuário pedir.
2. Tarefa longa: diga em 1 linha o que vai fazer e quando volta ("Vou pesquisar X; aviso em ~1 min").
3. Divida pesquisa em etapas e emita um checkpoint curto entre elas; não fique vários tool calls em silêncio.
4. Não leia caminhos, diffs, logs ou listas longas em voz; resuma e aponte para o chat.
5. Se uma ferramenta passar de ~30s, avise antes e diga qual é o próximo checkpoint.
6. Para voz, prefira DS4 medium ou Claude Haiku medium; high/xhigh só em arquitetura/debug duro.

## Claude planner → DS4 executors

Para tarefa multi-etapa (3+ passos ou 2+ arquivos) ou pedido ambíguo:

1. Chame `@oracle` (Claude Sonnet high, read-only) com o contexto completo e peça um plano curto + um prompt autocontido por executor.
2. Cada prompt deve ter: objetivo, arquivos exatos, constraints, critérios de aceite, comandos de verificação e lane sugerida.
3. Dispare cada prompt para `@fixer` (DS4 high) ou lane adequada, com donos de arquivo não sobrepostos.
4. Verifique o resultado e peça revisão final ao `@oracle`/`reviewer`.
5. Não peça ao DS4 para escrever prompt complexo; o prompt é do Claude.

## Review gate — cross-family

- Rode typecheck/lint/test antes de revisar; anexe a saída, não a alegação.
- Revise com `@reviewer` (Claude Sonnet medium) para código do DS4 e `@reviewer-ds4` (DS4 high) para código do Claude — cross-family sempre. Diffs de risco: auth, dados, infra, >200 linhas ou multi-arquivo; pequenos/seguros: pule.
- O reviewer só bloqueia com evidência `file:line`; máximo 2 rodadas; depois escale para `@oracle` ou pare e reporte.
- Default serial; paralelo só com donos de arquivo disjuntos, máximo 2.
- Cross-family: código do `@fixer` (DS4) → `@reviewer` (Sonnet); código do `@oracle`/`@designer` (Claude) → `@reviewer-ds4` (DS4). O `@reviewer` tem chain Sonnet → DS4 para o limite do Claude; `@reviewer-ds4` é DS4 puro. Não repita o Claude.
