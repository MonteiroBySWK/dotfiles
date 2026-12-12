--[[
  hypr/window_rules.lua — regras de janela (adaptadas do example/hyprland.lua)
  https://wiki.hypr.land/Configuring/Basics/Window-Rules/
]]

-- Ignora pedidos de maximize falsos de apps (annoyance clássica em tiling)
hl.window_rule({
  name           = "suppress-maximize-events",
  match          = { class = ".*" },
  suppress_event = "maximize",
})

-- Adoção genérica: qualquer janela aberta por um processo da árvore do
-- OpenCode (agente) vai para o workspace especial oculto, sem regra por app.
-- Sinal: AGENT_WINDOW=0 escapa; AGENT_WINDOW=1 adota. A env vem do
-- ~/.zshenv quando OPENCODE=1 (shells das sessões do OpenCode).
local function proc_is_agent(pid)
  local p = tonumber(pid)
  if not p then return false end
  for _ = 1, 10 do
    if p <= 1 then return false end

    local ef = io.open("/proc/" .. p .. "/environ", "rb")
    if ef then
      local env = ef:read("*a") or ""
      ef:close()
      if env:find("AGENT_WINDOW=0", 1, true) then return false end
      if env:find("AGENT_WINDOW=1", 1, true) then return true end
    end

    local sf = io.open("/proc/" .. p .. "/stat", "r")
    if not sf then return false end
    local stat = sf:read("*l") or ""
    sf:close()
    p = tonumber(stat:match("%)%s+(%d+)")) or 0
  end
  return false
end

hl.on("window.open", function(w)
  if w == nil or w.pid == nil or w.address == nil then return end
  if not proc_is_agent(w.pid) then return end
  hl.dispatch(hl.dsp.window.move({
    workspace = "special:agents",
    window    = "address:" .. w.address,
    follow    = false,
  }))
end)

-- Conserta drags quebrados de janelas XWayland (ex: IDEs JetBrains)
hl.window_rule({
  name        = "fix-xwayland-drags",
  match       = { class = "^$", title = "^$", xwayland = true,
                  float = true, fullscreen = false, pin = false },
  no_focus    = true,
})
