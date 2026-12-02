#!/usr/bin/env bash
# theme-toggle.sh — fonte unica do tema claro/escuro.
#
# O estado vive em ~/.local/state/theming/mode. O script aplica o modo no
# GTK/gsettings e avisa o Quickshell por IPC. No login ele e chamado com
# "apply" para restaurar a escolha persistida.
#
# Uso: theme-toggle.sh [dark|light|toggle|apply]
set -eu

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/theming"
STATE_FILE="$STATE_DIR/mode"
GTK3_DIR="$HOME/.config/gtk-3.0"
GTK4_DIR="$HOME/.config/gtk-4.0"

usage() {
	echo "uso: $0 [dark|light|toggle|apply]" >&2
	exit 2
}

arg="${1:-apply}"
case "$arg" in
	dark|light) mode="$arg" ;;
	toggle)
		cur="$(cat "$STATE_FILE" 2>/dev/null || echo dark)"
		if [ "$cur" = dark ]; then mode=light; else mode=dark; fi
		;;
	apply|"")
		mode="$(cat "$STATE_FILE" 2>/dev/null || echo dark)"
		;;
	*) usage ;;
esac
if [ "$mode" != dark ] && [ "$mode" != light ]; then usage; fi

mkdir -p "$STATE_DIR"
printf '%s\n' "$mode" >"$STATE_FILE.tmp"
mv "$STATE_FILE.tmp" "$STATE_FILE"

if [ "$mode" = dark ]; then
	scheme=prefer-dark
	gtk_theme=Breeze-Dark
	prefer_dark=true
else
	scheme=prefer-light
	gtk_theme=Breeze
	prefer_dark=false
fi

# GTK3 le o settings.ini de fato; o gsettings cobre libadwaita e o portal.
# O sed tambem conserta o typo "ggtk-theme-name" que existia no GTK4.
for f in "$GTK3_DIR/settings.ini" "$GTK4_DIR/settings.ini"; do
	[ -f "$f" ] || continue
	sed -i -E \
		-e "s/^ggtk-theme-name=.*/gtk-theme-name=$gtk_theme/" \
		-e "s/^gtk-theme-name=.*/gtk-theme-name=$gtk_theme/" \
		-e "s/^gtk-application-prefer-dark-theme=.*/gtk-application-prefer-dark-theme=$prefer_dark/" \
		"$f"
	# Avisa o GtkSettings que o arquivo mudou; sem isso o app aberto so
	# trocaria de tema no proximo start.
	touch "$f"
done

# colors.css e o snapshot do KDE para o tema escuro. No claro, o proprio
# Breeze define os 101 tokens; importar o snapshot escuro deixaria tudo
# escuro. No escuro o override continua, para nao mudar nada.
for css in "$GTK3_DIR/gtk.css" "$GTK4_DIR/gtk.css"; do
	[ -f "$css" ] || continue
	if [ "$mode" = dark ]; then
		printf "@import 'colors.css';\n" >"$css"
	else
		printf "/* claro: tokens do proprio tema Breeze */\n" >"$css"
	fi
	touch "$css"
done

gsettings set org.gnome.desktop.interface color-scheme "$scheme"
gsettings set org.gnome.desktop.interface gtk-theme "$gtk_theme"

# Apps KDE (Dolphin, Ark, Gwenview) leem [Colors:*] do kdeglobals, nao o
# portal. O helper copia os blocos do Breeze claro/escuro.
if command -v python3 >/dev/null 2>&1 && [ -f "$HOME/.config/theming/kde-colors.py" ]; then
	python3 "$HOME/.config/theming/kde-colors.py" "$mode" >/dev/null 2>&1 || true
fi

# Quickshell: se estiver rodando, aplica ao vivo. Se nao, ele le o state
# file na partida.
if command -v qs >/dev/null 2>&1; then
	qs -c bar ipc call theme apply "$mode" >/dev/null 2>&1 || true
fi

printf 'tema: %s\n' "$mode"
