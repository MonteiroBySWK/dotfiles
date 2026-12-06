--[[
  hypr/env.lua — variáveis de ambiente (convertido de env.conf)
  Carregado via require("env") em hyprland.lua
]]

--------------------------------
-- ENVIRONMENT VARIABLES
--------------------------------

hl.env("XCURSOR_THEME", "Bibata-Modern-Ice")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("GDK_DPI_SCALE", "1")

-- XDG SPECIFICATIONS
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")

hl.env("PANGOCAIRO_BACKEND", "fontconfig")

-- QT SPECIFICATIONS
-- O plugin kde le a paleta do kdeglobals, que o theme-toggle troca entre
-- BreezeLight/BreezeDark. O qt6ct estava configurado mas o pacote nunca foi
-- instalado, entao os apps Qt caiam no tema claro padrao.
hl.env("QT_QPA_PLATFORMTHEME", "kde")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
hl.env("QT_AUTO_SCREEN_SCALE_FACTOR", "1")
