--[[
  hypr/autostart.lua — programas executados no start
  https://wiki.hypr.land/Configuring/Basics/Autostart/
]]

hl.on("hyprland.start", function()
  -- WiFi: o rádio desligava sozinho e obrigava nm-aplet manual, que ainda
  -- duplicava o ícone de rede da barra. A permissão enable-disable-wifi
  -- já está liberada (nmcli general permissions).
  hl.exec_cmd("nmcli radio wifi on")
  -- swayosd-server e o popup de volume: sem ele rodando, swayosd-client
  -- nao tem para quem falar e as teclas de volume nao mostram nada.
  -- A guarda evita erro se o pacote for removido depois.
  -- swayosd-server via systemd: se cair, o Restart=always sobe de novo.
  -- O volume.sh ainda tem fallback para wpctl se o servidor estiver fora.
  hl.exec_cmd("systemctl --user import-environment WAYLAND_DISPLAY XDG_RUNTIME_DIR 2>/dev/null; systemctl --user start swayosd-server 2>/dev/null")
  -- EasyEffects headless: o popup de equalizador usa o socket dele.
  hl.exec_cmd("systemctl --user start easyeffects 2>/dev/null")
  -- Tema: aplica o modo persistido (dark/light) no GTK/portal e avisa o
  -- quickshell. Roda antes dele para o estado ja estar no disco.
  hl.exec_cmd("~/.config/theming/theme-toggle.sh apply")
  -- quickshell com a barra e os popups no MESMO processo (PopupShell).
  -- O `popup` continua no disco como fallback; a waybar fica desativada
  -- abaixo e o config waybar/ permanece no repo para rollback.
  hl.exec_cmd("command -v qs >/dev/null && setsid -f env QT_QUICK_BACKEND=software qs -c bar")
  -- hl.exec_cmd("waybar")
  hl.exec_cmd("hyprpaper")
  -- O mako saiu: o painel de notificacoes usa o servico NATIVO do
  -- quickshell, que se registra em org.freedesktop.Notifications. O mako
  -- ocupava esse mesmo nome e nao deixava o quickshell registrar.
  -- As teclas de volume NAO dependiam do mako: elas vao pelo
  -- swayosd-client, que continua no autostart acima.
  hl.exec_cmd("xdg-desktop-portal-hyprland")
  hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")
  hl.exec_cmd("hyprctl setcursor Bibata-Modern-Ice 24")
  hl.exec_cmd([[gsettings set org.gnome.desktop.interface cursor-theme 'Bibata-Modern-Ice']])
  hl.exec_cmd([[gsettings set org.gnome.desktop.interface cursor-size 24]])
end)
