pragma Singleton
import QtQuick

/*
 * Theme.qml — paleta unica da barra e dos popups.
 *
 * `mode` e "dark" ou "light". O estado vem do theme-toggle.sh via
 * `qs -c bar ipc call theme apply <modo>` e, na partida, de
 * ~/.local/state/theming/mode (lido em shell.qml).
 * Os valores dark sao os literais originais da paleta.
 */
QtObject {
	id: theme

	property string mode: "dark"
	readonly property bool dark: mode !== "light"

	function pick(d, l) {
		return theme.dark ? d : l;
	}

	// ---- superficies ----
	readonly property color background: pick("#1C1C1E", "#F2F2F7")
	readonly property color surface: pick("#2C2C2E", "#FFFFFF")
	readonly property color surfaceHover: pick("#3A3A3C", "#E5E5EA")
	readonly property color inputBackground: pick("#2C2C2E", "#FFFFFF")

	// ---- linhas ----
	readonly property color border: pick("#3A3A3C", "#C7C7CC")
	readonly property color borderStrong: pick("#48484A", "#C7C7CC")
	readonly property color borderSubtle: pick("#2A2A2C", "#E5E5EA")
	readonly property color borderAccent: pick("#1E3A5F", "#A9CEFF")
	readonly property color divider: pick("#3A3A3C", "#D8D8DD")
	readonly property color track: pick("#3A3A3C", "#C7C7CC")
	readonly property color switchOff: pick("#3A3A3C", "#AEAEB2")

	// ---- texto ----
	readonly property color text: pick("#F5F5F7", "#1C1C1E")
	readonly property color textSecondary: pick("#98989D", "#636366")
	readonly property color textMuted: pick("#636366", "#8E8E93")
	readonly property color textLabel: pick("#636366", "#636366")
	readonly property color accentText: "#FFFFFF"

	// ---- semanticas ----
	readonly property color accent: "#0A84FF"
	readonly property color danger: pick("#FF453A", "#D70015")
	readonly property color success: pick("#34C759", "#248A3D")
	readonly property color warning: pick("#FF9F0A", "#C25E00")
	readonly property color switchOn: "#34C759"

	// ---- slider / switch ----
	readonly property color sliderFill: pick("#F5F5F7", "#48484A")
	readonly property color knob: "#FFFFFF"
	readonly property color knobPressed: pick("#E8E8ED", "#E8E8ED")

	// ---- overlays ----
	readonly property color overlaySoft: pick("#26FFFFFF", "#14000000")
	readonly property color scrim: pick("#99000000", "#40000000")

	// ---- barra superior (sobre o papel de parede) ----
	readonly property color barBackground: pick("#4D000000", "#99FFFFFF")
	// capsula flutuante: so no modo claro (dark segue faixa cheia)

	readonly property color barText: pick("#FFFFFF", "#1C1C1E")
	readonly property color barTextDim: pick("#B3FFFFFF", "#991C1C1E")
	readonly property color barTextMuted: pick("#80FFFFFF", "#801C1C1E")
	readonly property color barTextFaded: pick("#66FFFFFF", "#661C1C1E")
	readonly property color barPillActive: pick("#33FFFFFF", "#1F000000")
	readonly property color barNight: pick("#FFB454", "#B45F06")
}
