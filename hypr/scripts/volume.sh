#!/usr/bin/env bash
# volume.sh up|down|mute|mic-mute
#
# O bind do Hyprland chama este script em vez do swayosd-client direto.
# Se o swayosd-server estiver de pe, o client mostra o popup e ajusta o
# volume. Se o servidor tiver morrido (OOM, crash), o wpctl ainda muda o
# volume sem popup -- a tecla nunca fica morta.
set -u

action="${1:-}"
sink='@DEFAULT_AUDIO_SINK@'
source='@DEFAULT_AUDIO_SOURCE@'
step=5

tem_osd() {
	pgrep -x swayosd-server >/dev/null 2>&1
}

case "$action" in
	up|down)
		if tem_osd; then
			if [ "$action" = up ]; then
				swayosd-client --output-volume raise --max-volume 120
			else
				swayosd-client --output-volume lower --max-volume 120
			fi
		else
			if [ "$action" = up ]; then
				wpctl set-volume "$sink" "${step}%+"
			else
				wpctl set-volume "$sink" "${step}%-"
			fi
		fi
		;;
	mute)
		if tem_osd; then
			swayosd-client --output-volume mute-toggle
		else
			wpctl set-mute "$sink" toggle
		fi
		;;
	mic-mute)
		if tem_osd; then
			swayosd-client --input-volume mute-toggle
		else
			wpctl set-mute "$source" toggle
		fi
		;;
	*)
		echo "uso: $0 up|down|mute|mic-mute" >&2
		exit 2
		;;
esac
