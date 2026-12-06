--[[
  hypr/monitors.lua — configuração de monitores
  https://wiki.hypr.land/Configuring/Basics/Monitors/

  Duas regras nomeadas (painel do notebook e monitor externo) e uma
  catch-all. A catch-all (output = "") é o que faz projetor e monitor
  emprestado funcionarem sem editar este arquivo: qualquer saída que não
  caia em regra nomeada herda ela. Não existe chave "fallback" em
  hl.monitor — o fallback é output vazio.
]]

-- Painel do notebook. mode "preferred" deixa o Hyprland escolher, em vez de
-- fixar 1920x1080@60 — o painel só tem esse modo, e a escolha sobrevive a um
-- notebook diferente.
hl.monitor({
  output   = "eDP-1",
  mode     = "preferred",
  position = "auto",
  scale    = 1,
})

-- Monitor externo RGT RGT1352 (21.7", 1920x1080). O EDID deste painel e
-- quebrado: o timing preferido declarado e 1024x768 (e o DTD de tamanho
-- fisico tambem aponta para 1024x768), enquanto o 1080p so aparece nos
-- standard timings/CTA. Fixar o modo nativo evita cair no 1024x768 e
-- dispensa o `hyprctl keyword monitor "HDMI-A-1,..."` manual a cada sessao.
hl.monitor({
  output   = "HDMI-A-1",
  mode     = "1920x1080@60",
  position = "-1920x0", -- a esquerda do painel do notebook (eDP-1 em 0x0)
  scale    = 1,
})

-- Catch-all. mode "highrr" = maior refresh rate que a saida suporta.
-- "preferred" seguia o modo marcado como preferido no EDID, que neste
-- monitor e 1920x1080@60 -- ou seja, perdia os 120Hz que a configuracao
-- antiga fixava. "highrr" mantem o maior refresh em qualquer saida nova.
-- position "auto-left" coloca a saida desconhecida a esquerda da primeira,
-- que e como o monitor de casa fica na mesa. Uma linha para trocar.
hl.monitor({
  output   = "",
  mode     = "highrr",
  position = "auto-left",
  scale    = 1,
})