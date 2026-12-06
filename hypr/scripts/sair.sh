#!/bin/sh
# Super+M: sair do Hyprland com confirmacao. Sem o menu (wofi), nao sai.
resp=$(printf 'Sair\nCancelar' | wofi --dmenu --prompt "Encerrar a sessao?" --cache-file /dev/null 2>/dev/null)
[ "$resp" = "Sair" ] || exit 0
hyprctl dispatch 'hl.dsp.exit()'
