//@ pragma IconTheme breeze
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower
import Quickshell.Services.Pipewire
import Quickshell.Wayland

/*
 * quickshell/bar/shell.qml — barra superior estilo macOS
 *
 * Config separado (`qs -c bar`) para conviver com o `popup` enquanto a
 * troca nao acontece. Nada aqui depende da waybar: os cliques chamam o
 * open.sh que ja abre os paineis do config popup.
 *
 * Fase 1: esqueleto, workspaces, titulo, relogio, tray, bateria, volume
 * e rede. Os demais modulos entram na fase 2.
 */

ShellRoot {
	id: root

	readonly property int barHeight: 24
	// Super+R alterna para a waybar escondendo a barra; o processo
	// continua vivo para notificacoes/popups.
	property bool barVisible: true
	// Auto-hide em fullscreen, POR MONITOR: o fullscreen de uma tela nao
	// pode esconder (nem mostrar) a barra da outra.
	property var fsScreens: []
	property var monGeom: ({})
	property var revealedScreens: ({})

	function screenHasFs(name) {
		return root.fsScreens.indexOf(name) >= 0;
	}

	function isRevealed(name) {
		return root.revealedScreens[name] === true;
	}

	function setRevealed(name, v) {
		if (root.revealedScreens[name] === v)
			return;
		const m = Object.assign({}, root.revealedScreens);
		m[name] = v;
		root.revealedScreens = m;
	}

	// Com uma tela em fullscreen, a barra dela aparece quando o ponteiro
	// encosta na faixa da barra. Lemos a posicao do cursor por IPC: uma
	// layer surface criada dinamicamente nao entregava hover aqui.
	function checkCursor(txt) {
		const parts = txt.trim().split(",");
		if (parts.length < 2)
			return;
		const x = parseInt(parts[0], 10);
		const y = parseInt(parts[1], 10);
		if (isNaN(x) || isNaN(y))
			return;
		let nome = "";
		for (const n in root.monGeom) {
			const g = root.monGeom[n];
			if (x >= g.x && x < g.x + g.w
				&& y >= g.y && y < g.y + g.h) {
				nome = n;
				break;
			}
		}
		if (nome === "" || root.fsScreens.indexOf(nome) < 0)
			return;
		const g = root.monGeom[nome];
		root.setRevealed(nome, (y - g.y) <= root.barHeight);
	}

	// clients + monitors dizem, por tela, se a workspace ativa tem uma
	// janela em fullscreen. O activewindow sozinho so reflete o foco.
	function parseFs(out) {
		try {
			const a = out.indexOf("@@");
			if (a < 0)
				return;
			const clients = JSON.parse(out.slice(0, a));
			const monitors = JSON.parse(out.slice(a + 2));
			const active = {};
			for (const m of monitors)
				active[m.id] = m.activeWorkspace ? m.activeWorkspace.id : -1;
			const fs = [];
			for (const c of clients) {
				if (!c.mapped || c.hidden)
					continue;
				if ((c.fullscreen || 0) === 0)
					continue;
				if (!c.workspace || c.workspace.id !== active[c.monitor])
					continue;
				const m = monitors.find(x => x.id === c.monitor);
				if (m && fs.indexOf(m.name) < 0)
					fs.push(m.name);
			}
			const geo = {};
			for (const m of monitors)
				geo[m.name] = { x: m.x, y: m.y, w: m.width, h: m.height };
			root.monGeom = geo;
			root.fsScreens = fs;
		} catch (e) {
			// estado anterior fica valendo
		}
	}

	IpcHandler {
		target: "bar"

		function showBar() {
			root.barVisible = true;
		}

		function hideBar() {
			root.barVisible = false;
		}

		function toggleBar() {
			root.barVisible = !root.barVisible;
		}

		function setDnd(on: bool) {
			Dnd.enabled = on;
		}

		function dndState(): bool {
			return Dnd.enabled;
		}

		function toggleDnd() {
			root.toggleDnd();
		}

		function keyboard() {
			root.toggleKbd();
		}




	}

	IpcHandler {
		target: "theme"

		function apply(mode: string) {
			Theme.mode = (mode === "light" ? "light" : "dark");
		}
	}

	// Estado inicial do tema: lido uma vez. Arquivo ausente ou
	// qualquer valor diferente de "light" mantem o escuro.
	Process {
		id: themeInitProc
		running: true
		command: ["cat", "/home/monteiro/.local/state/theming/mode"]
		stdout: StdioCollector {
			id: themeInitOut
			onStreamFinished: {
				Theme.mode = (themeInitOut.text.trim() === "light" ? "light" : "dark");
			}
		}
	}

	readonly property int barMargin: 12
	readonly property string iconFont: "JetBrainsMono Nerd Font"
	readonly property string textFont: "Inter"
	readonly property color fg: Theme.barText
	readonly property color dim: Theme.barTextDim
	readonly property color pillActive: Theme.barPillActive

	// ------------------------------------------------------------------
	// Relogio
	// ------------------------------------------------------------------
	property string clockText: root.formatNow()
	// Nao Perturbe: estado compartilhado com o PopupShell (singleton).
	// Esmaece o relogio e suprime os toasts.
	readonly property bool dnd: Dnd.enabled

	function pad2(n) {
		return (n < 10 ? "0" : "") + n;
	}

	function formatNow() {
		const d = new Date();
		return root.pad2(d.getHours()) + ":" + root.pad2(d.getMinutes())
			+ " - " + root.pad2(d.getDate()) + "/"
			+ root.pad2(d.getMonth() + 1) + "/" + d.getFullYear();
	}

	Timer {
		interval: 1000
		repeat: true
		running: true
		onTriggered: root.clockText = root.formatNow()
	}

	// ------------------------------------------------------------------
	// Abrir os paineis do config popup
	// ------------------------------------------------------------------
	Process {
		id: popupProc
		command: ["/home/monteiro/.config/quickshell/popup/open.sh",
			"volume"]
		running: false
	}

	function openPopup(which) {
		if (popupProc.running)
			return;
		popupProc.command = ["/home/monteiro/.config/quickshell/popup/open.sh",
			which];
		popupProc.running = true;
	}

	Process {
		id: nmtuiProc
		command: ["kitty", "-e", "nmtui"]
		running: false
	}

	function openNmtui() {
		nmtuiProc.running = false;
		nmtuiProc.running = true;
	}

	Process {
		id: pavuProc
		command: ["pavucontrol"]
		running: false
	}

	function openPavucontrol() {
		if (!pavuProc.running)
			pavuProc.running = true;
	}

	function toggleMute() {
		if (root.sink && root.sink.audio)
			root.sink.audio.muted = !root.sink.audio.muted;
	}

	// Perfil de energia pelo mesmo script do TLP que a waybar usa. O
	// script cicla performance -> balanced -> power-saver e espera a
	// aplicacao antes de sair; por isso o refresh do status no onExited.
	Process {
		id: tlpToggleProc
		command: ["/home/monteiro/.config/waybar/scripts/tlp.sh", "toggle"]
		running: false
		onExited: {
			tlpProc.running = false;
			tlpProc.running = true;
		}
	}

	function toggleTlp() {
		if (!tlpToggleProc.running)
			tlpToggleProc.running = true;
	}

	// bluetoothctl e o que existe instalado (blueman-manager nao esta).
	// Abre no kitty, o mesmo terminal usado pelo nmtui.
	Process {
		id: btctlProc
		command: ["kitty", "-e", "bluetoothctl"]
		running: false
	}

	function openBtctl() {
		if (!btctlProc.running)
			btctlProc.running = true;
	}

	function toggleBluetooth() {
		const ad = Bluetooth.defaultAdapter;
		if (ad)
			ad.enabled = !ad.enabled;
	}

	function toggleNightlight() {
		nightToggle.running = false;
		nightToggle.running = true;
	}

	function toggleDnd() {
		Dnd.enabled = !Dnd.enabled;
	}

	// ------------------------------------------------------------------
	// Navegacao por teclado (Super+F2). A barra captura o teclado so
	// enquanto kbdMode esta ligado; setas andam, Enter abre, Esc sai.
	// ------------------------------------------------------------------
	property bool kbdMode: false
	property int kbdIndex: 0

	// Cada monitor tem a sua barra (Variants), entao a navegacao precisa
	// ficar restrita ao monitor focado.
	readonly property string focusedScreen: Hyprland.focusedMonitor
		? Hyprland.focusedMonitor.name : ""

	function onFocusedBar(win) {
		return !root.focusedScreen
			|| (win && win.screen && win.screen.name === root.focusedScreen);
	}

	// Barra do monitor focado: so ela recebe o teclado e a lista de
	// modulos vem do contentItem dela (duas barras = dois monitores).
	property var kbdBar: null

	function kbdList() {
		const b = root.kbdBar;
		if (!b)
			return [];
		const out = [];
		const pilha = [b.contentItem];
		while (pilha.length > 0) {
			const item = pilha.pop();
			const filhos = item.children || [];
			for (let i = 0; i < filhos.length; i++) {
				const c = filhos[i];
				if (c.label !== undefined && c.label !== "" && c.visible)
					out.push(c);
				pilha.push(c);
			}
		}
		return out.sort((a, b) => a.sceneX() - b.sceneX());
	}

	function kbdRefocus() {
		const l = root.kbdList();
		for (const m of BarKbd.items)
			m.kbdFocus = false;
		if (!l.length)
			return;
		root.kbdIndex = Math.max(0, Math.min(root.kbdIndex, l.length - 1));
		l[root.kbdIndex].kbdFocus = true;
	}

	function toggleKbd() {
		root.kbdMode = !root.kbdMode;
		if (!root.kbdMode)
			root.kbdExit();
	}

	function kbdMove(delta) {
		const l = root.kbdList();
		if (!l.length)
			return;
		root.kbdIndex = (root.kbdIndex + delta + l.length) % l.length;
		root.kbdRefocus();
	}

	function kbdActivate() {
		const l = root.kbdList();
		if (l.length)
			l[root.kbdIndex].activate();
		// O popup precisa do teclado: devolve o foco.
		root.kbdExit();
	}

	function kbdExit() {
		root.kbdMode = false;
		for (const m of BarKbd.items)
			m.kbdFocus = false;
	}

	// A barra do monitor focado se registra em kbdBar no onKbdModeChanged;
	// o refoco espera esse registro.
	Timer {
		id: kbdFocusTimer
		interval: 60
		onTriggered: {
			root.kbdIndex = 0;
			root.kbdRefocus();
		}
	}

	function kbdKey(event) {
		if (!root.kbdMode)
			return;
		if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
			root.kbdMove(-1);
		} else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
			root.kbdMove(1);
		} else if (event.key === Qt.Key_Return || event.key === Qt.Key_Space) {
			root.kbdActivate();
		} else if (event.key === Qt.Key_Escape) {
			root.kbdExit();
		} else {
			return;
		}
		event.accepted = true;
	}

	// ------------------------------------------------------------------
	// Texto para os detalhes (Option/Alt e menus de contexto)
	// ------------------------------------------------------------------
	function formatDuration(seconds) {
		if (!seconds || seconds <= 0 || !isFinite(seconds))
			return "—";
		const min = Math.round(seconds / 60);
		if (min < 60)
			return min + " min";
		return Math.floor(min / 60) + "h " + (min % 60) + "min";
	}

	function sinkLabel() {
		const s = root.sink;
		if (!s)
			return "—";
		return s.description || s.nickname || s.name || "—";
	}

	function sourceLabel() {
		const s = Pipewire.defaultAudioSource;
		if (!s)
			return "—";
		return s.description || s.nickname || s.name || "—";
	}

	function detailAudio() {
		return [
			["Saída", root.sinkLabel()],
			["Entrada", root.sourceLabel()],
			["Volume", root.muted ? "mudo" : root.volumePct + "%"]
		];
	}

	function detailBattery() {
		const b = root.bat;
		if (!b)
			return [["Bateria", "não detectada"]];
		const rows = [["Carga", root.batPct + "%"]];
		if (b.energy > 0) {
			let e = b.energy.toFixed(1) + " Wh";
			if (b.energyCapacity > 0)
				e += " / " + b.energyCapacity.toFixed(1) + " Wh";
			rows.push(["Energia", e]);
		}
		if (b.changeRate)
			rows.push(["Taxa", b.changeRate.toFixed(1) + " W"]);
		rows.push([root.charging ? "Até cheia" : "Restante",
			root.formatDuration(root.charging ? b.timeToFull : b.timeToEmpty)]);
		if (b.healthSupported && b.healthPercentage > 0)
			rows.push(["Saúde", Math.round(b.healthPercentage) + "%"]);
		return rows;
	}

	function detailBluetooth() {
		const ad = Bluetooth.defaultAdapter;
		const rows = [["Adaptador", ad
			? (ad.enabled ? "ligado" : "desligado") : "indisponível"]];
		const ds = Bluetooth.devices.values.filter(d => d.connected);
		rows.push(["Conectados", ds.length
			? ds.map(d => d.name || d.deviceName || d.address).join(", ")
			: "nenhum"]);
		return rows;
	}

	function detailSysinfo() {
		const t = root.sysTooltip;
		if (!t)
			return [["Recursos", "sem leitura"]];
		return t.split(/\r|\n/).filter(l => l.trim() !== "")
			.map(l => [l, ""]);
	}

	function detailNetwork() {
		return [
			["Conexão", root.netLabel || "—"],
			["Tipo", root.netKind === "wifi" ? "Wi-Fi"
				: (root.netKind === "eth" ? "Ethernet" : "—")]
		];
	}

	function detailBrightness() {
		return [["Brilho", root.brightPct >= 0
			? root.brightPct + "%" : "—"]];
	}

	function detailNightlight() {
		return [["Night light", root.nightClass === "on"
			? "ligado" : "desligado"]];
	}

	function detailTlp() {
		const t = root.tlpTooltip;
		if (!t)
			return [["Perfil", root.tlpText || "—"]];
		return t.split(/\r|\n/).filter(l => l.trim() !== "").map(l => {
			const i = l.indexOf(":");
			return i > 0 ? [l.slice(0, i), l.slice(i + 1).trim()] : [l, ""];
		});
	}

	readonly property var _diasSemana: ["domingo", "segunda-feira",
		"terça-feira", "quarta-feira", "quinta-feira", "sexta-feira",
		"sábado"]
	readonly property var _mesesAno: ["janeiro", "fevereiro", "março",
		"abril", "maio", "junho", "julho", "agosto", "setembro",
		"outubro", "novembro", "dezembro"]

	function detailClock() {
		const d = new Date();
		return [
			["Data", root._diasSemana[d.getDay()] + ", " + d.getDate()
				+ " de " + root._mesesAno[d.getMonth()] + " de "
				+ d.getFullYear()],
			["Hora", root.pad2(d.getHours()) + ":" + root.pad2(d.getMinutes())],
			["Não Perturbe", root.dnd ? "ativado" : "desativado"]
		];
	}

	// ------------------------------------------------------------------
	// Volume (PipeWire nativo, sem processo)
	// ------------------------------------------------------------------
	PwObjectTracker {
		objects: [root.sink]
	}

	readonly property var sink: Pipewire.defaultAudioSink
	readonly property int volumePct: root.sink && root.sink.audio
		? Math.round(root.sink.audio.volume * 100) : 0
	readonly property bool muted: root.sink && root.sink.audio
		? root.sink.audio.muted : false

	readonly property var _volIcons: ["\uf026", "\uf027", "\uf028"]

	function volumeIcon() {
		if (root.muted)
			return "\uf026";
		const nome = root.sink && root.sink.name ? root.sink.name : "";
		// bluez_output (A2DP) e fone/headset; o waybar mostra o mesmo
		// icone de headphone nesse caso.
		if (nome.indexOf("bluez") >= 0)
			return "\uf025";
		return root.volumePct < 34 ? "\uf027"
			: (root.volumePct < 67 ? "\uf028" : "\uf028");
	}

	function bumpVolume(delta) {
		if (!root.sink || !root.sink.audio)
			return;
		const v = root.sink.audio.volume + delta;
		root.sink.audio.volume = Math.max(0, Math.min(1.5, v));
	}

	// ------------------------------------------------------------------
	// Rede (uma chamada de nmcli a cada 5 s)
	// ------------------------------------------------------------------
	property string netLabel: ""
	property string netKind: ""   // wifi, eth ou vazio

	Process {
		id: netProc
		command: ["nmcli", "-t", "-f", "TYPE,STATE,CONNECTION,DEVICE",
			"device"]
		running: false

		stdout: StdioCollector {
			onStreamFinished: root.parseNet(text)
		}
	}

	Timer {
		interval: 5000
		repeat: true
		running: true
		triggeredOnStart: true
		onTriggered: {
			if (!netProc.running)
				netProc.running = true;
		}
	}

	// nmcli -t escapa ':' como '\:' dentro dos campos. Sem respeitar o
	// escape, um SSID com dois-pontos parte a linha no meio.
	function splitNmcli(line) {
		const out = [];
		let atual = "";
		for (let i = 0; i < line.length; i++) {
			const c = line[i];
			if (c === "\\" && i + 1 < line.length) {
				atual += line[i + 1];
				i++;
			} else if (c === ":") {
				out.push(atual);
				atual = "";
			} else {
				atual += c;
			}
		}
		out.push(atual);
		return out;
	}

	function parseNet(text) {
		root.netKind = "";
		root.netLabel = "";
		for (const linha of text.split("\n")) {
			if (!linha)
				continue;
			const f = root.splitNmcli(linha);
			// TYPE:STATE:CONNECTION:DEVICE
			if (f.length < 4)
				continue;
			if (f[1] !== "connected")
				continue;
			if (f[0] === "wifi") {
				root.netKind = "wifi";
				root.netLabel = f[2];
				return;
			}
			if (f[0] === "ethernet" && !root.netKind) {
				root.netKind = "eth";
				root.netLabel = f[3];
			}
		}
	}

	// ------------------------------------------------------------------
	// Bateria (UPower)
	// ------------------------------------------------------------------
	readonly property var bat: UPower.displayDevice
	// O quickshell entrega 0.0..1.0 (medido: 0.85), nao 0..100 como o
	// upower CLI. Sem o *100 a barra mostrava "1%".
	readonly property int batPct: root.bat
		? Math.round(root.bat.percentage * 100) : -1

	// So `Charging` (e PendingCharge) pinta de verde. FullyCharged e o
	// estado de bateria cheia plugada -- a waybar tambem nao aplica a
	// classe .charging nesse caso.
	readonly property bool charging: root.bat
		&& (root.bat.state === UPowerDeviceState.Charging
			|| root.bat.state === UPowerDeviceState.PendingCharge)

	function bateriaIcone(pct) {
		if (pct < 0)
			return "";
		if (pct < 15)
			return "\uf244";
		if (pct < 35)
			return "\uf243";
		if (pct < 60)
			return "\uf242";
		if (pct < 90)
			return "\uf241";
		return "\uf240";
	}

	// ------------------------------------------------------------------
	// Brilho (brightnessctl, uma leitura a cada 5 s)
	// ------------------------------------------------------------------
	property int brightPct: -1

	Process {
		id: brightProc
		command: ["brightnessctl", "-m"]
		running: false

		stdout: StdioCollector {
			onStreamFinished: {
				// "amdgpu_bl1,backlight,65535,100%,65535"
				const f = text.trim().split(",");
				const pct = f.length > 3 ? parseInt(f[3]) : NaN;
				if (!isNaN(pct))
					root.brightPct = pct;
			}
		}
	}

	Process {
		id: brightScroll
		command: ["/home/monteiro/.config/hypr/scripts/brightness.sh",
			"up", "1", "quiet"]
		running: false
	}

	Timer {
		interval: 5000
		repeat: true
		running: true
		triggeredOnStart: true
		onTriggered: {
			if (!brightProc.running)
				brightProc.running = true;
		}
	}

	// Mesma escala de glifos do modulo backlight da waybar.
	readonly property var _brightIcons: ["\ue38d", "\ue3d3", "\ue3d1",
		"\ue3cf", "\ue3ce", "\ue3cd", "\ue3ca", "\ue3c8", "\ue39b"]

	function brightIcon() {
		if (root.brightPct < 0)
			return "\ue3ce";
		const i = Math.max(0, Math.min(8,
			Math.round(root.brightPct / 100 * 8)));
		return root._brightIcons[i];
	}

	function bumpBrightness(up) {
		brightScroll.command = ["/home/monteiro/.config/hypr/scripts/brightness.sh",
			up ? "up" : "down", "1", "quiet"];
		brightScroll.running = false;
		brightScroll.running = true;
	}

	// ------------------------------------------------------------------
	// TLP (perfil de energia)
	// ------------------------------------------------------------------
	property string tlpText: ""
	property string tlpClass: ""
	property string tlpTooltip: ""

	Process {
		id: tlpProc
		command: ["/home/monteiro/.config/waybar/scripts/tlp.sh", "status"]
		running: false

		stdout: StdioCollector {
			onStreamFinished: {
				try {
					const d = JSON.parse(text);
					root.tlpText = d.text || "";
					root.tlpClass = d.class || "";
					root.tlpTooltip = d.tooltip || "";
				} catch (e) {
				}
			}
		}
	}

	Timer {
		interval: 30000
		repeat: true
		running: true
		triggeredOnStart: true
		onTriggered: {
			if (!tlpProc.running)
				tlpProc.running = true;
		}
	}

	// ------------------------------------------------------------------
	// Bluetooth
	// ------------------------------------------------------------------
	property string btText: ""
	property string btClass: ""

	Process {
		id: btProc
		command: ["/home/monteiro/.config/waybar/scripts/bt.sh"]
		running: false

		stdout: StdioCollector {
			onStreamFinished: {
				try {
					const d = JSON.parse(text);
					root.btText = d.text || "";
					root.btClass = d.class || "";
				} catch (e) {
				}
			}
		}
	}

	Timer {
		interval: 5000
		repeat: true
		running: true
		triggeredOnStart: true
		onTriggered: {
			if (!btProc.running)
				btProc.running = true;
		}
	}

	// ------------------------------------------------------------------
	// Sysinfo (o script da waybar roda em laco; lemos cada linha)
	// ------------------------------------------------------------------
	property string sysText: ""
	property string sysClass: "normal"
	property string sysTooltip: ""

	Process {
		id: sysProc
		command: ["/home/monteiro/.config/waybar/scripts/sysinfo.sh"]
		running: true

		stdout: SplitParser {
			onRead: (line) => {
				try {
					const d = JSON.parse(line);
					root.sysText = d.text || "";
					root.sysClass = d.class || "normal";
					root.sysTooltip = d.tooltip || "";
				} catch (e) {
				}
			}
		}
	}

	function sysColor() {
		if (root.sysClass === "critico")
			return Theme.danger;
		if (root.sysClass === "atencao")
			return Theme.warning;
		if (root.sysClass === "erro")
			return Theme.textMuted;
		return Theme.textSecondary;
	}

	// ------------------------------------------------------------------
	// Nightlight
	// ------------------------------------------------------------------
	property string nightText: ""
	property string nightClass: ""

	Process {
		id: nightProc
		command: ["/home/monteiro/.config/waybar/scripts/nightlight.sh",
			"status"]
		running: false

		stdout: StdioCollector {
			onStreamFinished: {
				try {
					const d = JSON.parse(text);
					root.nightText = d.text || "";
					root.nightClass = d.class || "";
				} catch (e) {
				}
			}
		}
	}

	Process {
		id: nightToggle
		command: ["/home/monteiro/.config/waybar/scripts/nightlight.sh",
			"toggle"]
		running: false
		onExited: {
			if (!nightProc.running)
				nightProc.running = true;
		}
	}

	Timer {
		interval: 30000
		repeat: true
		running: true
		triggeredOnStart: true
		onTriggered: {
			if (!nightProc.running)
				nightProc.running = true;
		}
	}

	// ------------------------------------------------------------------
	// Janela ativa (titulo + icone)
	// ------------------------------------------------------------------
	readonly property var activeTop: Hyprland.activeToplevel
	// Fallback: ao reiniciar a barra no meio da sessao o Quickshell so
	// conhece toplevels abertos depois dele; activeToplevel fica null
	// ate abrir uma janela nova. Enquanto isso, o hyprctl preenche.
	property string activeTitleFallback: ""
	readonly property string activeTitle: root.activeTop
		&& root.activeTop.title ? root.activeTop.title : root.activeTitleFallback

	// O HyprlandToplevel do quickshell nao traz appId nesta versao (vem
	// vazio), entao a classe vem do hyprctl a cada troca de foco. E uma
	// consulta por foco, nao polling.
	property string activeClass: ""

	Process {
		id: activeWinProc
		command: ["hyprctl", "-j", "activewindow"]
		running: false

		stdout: StdioCollector {
			onStreamFinished: {
				try {
					const d = JSON.parse(text);
					root.activeClass = d.class || "";
					root.activeTitleFallback = d.title || "";
				} catch (e) {
					root.activeClass = "";
				}
			}
		}
	}

	// classe -> nome de icone do tema. `org.kde.konsole`, por exemplo,
	// nao existe no breeze; utilities-terminal existe.
	function appIconName() {
		const c = root.activeClass;
		if (!c)
			return "";
		if (Quickshell.hasThemeIcon(c))
			return c;
		if (c.indexOf("konsole") >= 0
				&& Quickshell.hasThemeIcon("utilities-terminal"))
			return "utilities-terminal";
		return "";
	}

	function refreshActiveClass() {
		if (activeWinProc.running)
			return;
		activeWinProc.running = true;
	}


	Component.onCompleted: root.refreshActiveClass()
	onActiveTopChanged: root.refreshActiveClass()

	// hyprctl e a fonte confiavel de classe, titulo e fullscreen: o
	// activeToplevel do Quickshell fica nulo quando a barra reinicia no
	// meio da sessao. 1,5s de um processo curto cobre tambem a troca de
	// fullscreen, que nao muda o foco.
	Timer {
		interval: 1500
		repeat: true
		triggeredOnStart: true
		running: true
		onTriggered: {
			root.refreshActiveClass();
			if (!fsProc.running)
				fsProc.running = true;
		}
	}

	Process {
		id: fsProc
		command: ["/bin/sh", "-c",
			"hyprctl -j clients; echo @@; hyprctl -j monitors"]
		stdout: StdioCollector {
			id: fsOut
			onStreamFinished: root.parseFs(fsOut.text)
		}
	}

	// So roda enquanto alguma tela esta em fullscreen.
	Timer {
		interval: 250
		repeat: true
		running: root.fsScreens.length > 0
		onTriggered: {
			if (!cursorProc.running)
				cursorProc.running = true;
		}
	}

	Process {
		id: cursorProc
		command: ["hyprctl", "cursorpos"]
		stdout: StdioCollector {
			id: cursorOut
			onStreamFinished: root.checkCursor(cursorOut.text)
		}
	}

	// ------------------------------------------------------------------
	// Elementos reutilizaveis
	// ------------------------------------------------------------------
	component BarText: Text {
		color: root.fg
		font.family: root.textFont
		// Noto Sans 14px tem altura de x equivalente ao SF Pro 13pt do
		// menu bar; em 13px a barra parecia comprimida ao lado da waybar.
		font.pixelSize: 14
		verticalAlignment: Text.AlignVCenter
	}

	component IconText: Text {
		color: root.fg
		font.family: root.iconFont
		font.pixelSize: 15
		verticalAlignment: Text.AlignVCenter
	}

	// ------------------------------------------------------------------
	// A barra, uma por monitor
	// ------------------------------------------------------------------
	Variants {
		model: Quickshell.screens

		delegate: PanelWindow {
			id: bar
			required property var modelData

			screen: modelData
			readonly property bool hasFs: root.screenHasFs(screen.name)
			readonly property bool revealed: root.isRevealed(screen.name)
			visible: root.barVisible && (!bar.hasFs || bar.revealed)
			anchors {
				top: true
				left: true
				right: true
			}
			implicitHeight: root.barHeight
			color: "transparent"
			Connections {
				target: root
				function onKbdModeChanged() {
					if (root.kbdMode && root.onFocusedBar(bar)) {
						root.kbdBar = bar;
						kbdFocusTimer.restart();
					} else if (!root.kbdMode && root.kbdBar === bar) {
						root.kbdBar = null;
					}
				}
			}

			focusable: root.kbdMode && root.onFocusedBar(bar)
			WlrLayershell.keyboardFocus: root.kbdMode
				&& root.onFocusedBar(bar)
				? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

			// Auto reserva a zona exclusiva a partir da altura
			// implicita; em fullscreen revelado a barra sobrepoe.
			exclusionMode: (bar.hasFs && bar.revealed)
				? ExclusionMode.Ignore : ExclusionMode.Auto

			// ------------------------------------------------------------------
			// Overflow do cluster direito (estado local desta janela)
			// ------------------------------------------------------------------
			// `hidden` guarda as chaves escondidas ("brightness", "tray2",
			// ...). `trayShown` e derivado dele. Cada monitor tem o seu,
			// porque a largura disponivel e a da tela dele.
			property var hidden: ({})
			property bool chevronShown: false

			// Menu (chevron ou contexto). Uma janela por monitor.
			property bool menuOpen: false
			property bool detailOpen: false
			property string menuTitle: ""
			property var menuItems: []
			property bool menuWide: false
			property real menuX: 0
			// Composicao do overflow quando o menu abriu. Se ela mudar
			// enquanto o menu esta aberto, ele fecha: as acoes eram
			// para itens que deixaram de estar ocultos.
			property var menuHidden: ({})

			// Itens da bandeja sem o EasyEffects, na ordem do modelo.
			readonly property var trayEntries: {
				const out = [];
				const vals = SystemTray.items.values || [];
				for (let i = 0; i < vals.length; i++) {
					const it = vals[i];
					if (!it)
						continue;
					if (/easyeffects/i.test([it.id, it.title,
							it.tooltipTitle, it.icon].join(" ")))
						continue;
					out.push(it);
				}
				return out;
			}

			readonly property int trayShown: {
				let n = bar.trayEntries.length;
				for (let i = 0; i < bar.trayEntries.length; i++) {
					if (bar.hidden["tray" + i])
						n--;
				}
				return n;
			}

			// Ordem visual dos modulos que podem ser escondidos. O relogio
			// nunca entra: ele e o ultimo a sair.
			readonly property var moduleUnits: [
				{ key: "network", item: netModule },
				{ key: "volume", item: volumeModule },
				{ key: "brightness", item: brightnessModule },
				{ key: "battery", item: batteryModule },
				{ key: "bluetooth", item: bluetoothModule },
				{ key: "notifications", item: notificationsModule },
				{ key: "sysinfo", item: sysinfoModule },
				{ key: "nightlight", item: nightlightModule },
				{ key: "tlp", item: tlpModule }
			]

			// Largura natural do titulo, medida fora da caixa. titleBox
			// nao pode depender de titleRow.implicitWidth: ele ja vem
			// truncado por titleText.width, o que fechava um ciclo e
			// deixava o titulo com a largura do icone.
			readonly property real titleNaturalWidth: titleIcon.visible
				? titleIcon.width + titleRow.spacing + titleText.implicitWidth
				: titleText.implicitWidth
			readonly property real titleWanted: Math.min(
				bar.titleNaturalWidth, 620)
			// O titulo nunca reserva o espaco do relogio; se o cluster
			// minimo nao couber, o titulo encolhe (titleBox.width).
			readonly property real titleReserve: Math.min(bar.titleWanted,
				Math.max(0, bar.width - wsRow.width
					- 2 * root.barMargin - 16
					- clockModule.implicitWidth))
			readonly property real baseNoChevron: bar.width - wsRow.width
				- bar.titleReserve - 2 * root.barMargin - 16
			readonly property real chevronReserve: chevron.implicitWidth
				+ rightRow.spacing

			function normalizedHidden() {
				const known = {};
				for (let i = 0; i < bar.moduleUnits.length; i++)
					known[bar.moduleUnits[i].key] = true;
				const o = {};
				for (const k in bar.hidden) {
					if (!bar.hidden[k])
						continue;
					if (k.indexOf("tray") === 0) {
						const n = parseInt(k.slice(4));
						if (!isNaN(n) && n < bar.trayEntries.length)
							o[k] = true;
					} else if (known[k]) {
						o[k] = true;
					}
				}
				return o;
			}

			// Assinatura estavel do conjunto escondido, para comparar
			// o snapshot do menu com o estado atual sem depender da
			// identidade dos objetos.
			function hiddenSignature(m) {
				const keys = [];
				for (const k in m) {
					if (m[k])
						keys.push(k);
				}
				keys.sort();
				return keys.join(",");
			}

			// O menu aberto guarda um snapshot do overflow; se o
			// conjunto escondido mudar, as acoes deixam de valer.
			function closeMenuIfHiddenChanged() {
				if ((bar.menuOpen || bar.detailOpen)
						&& bar.hiddenSignature(bar.normalizedHidden())
							!== bar.hiddenSignature(bar.menuHidden))
					bar.closeMenu();
			}

			function trayCount(h) {
				let n = bar.trayEntries.length;
				for (let i = 0; i < bar.trayEntries.length; i++) {
					if (h["tray" + i])
						n--;
				}
				return n;
			}

			function clusterWidth(h, withChevron) {
				const widths = [];
				if (withChevron)
					widths.push(chevron.implicitWidth);
				const tc = bar.trayCount(h);
				if (tc > 0)
					widths.push(tc * 18 + (tc - 1) * trayRow.spacing);
				for (let i = 0; i < bar.moduleUnits.length; i++) {
					const u = bar.moduleUnits[i];
					if (!h[u.key] && u.item)
						widths.push(u.item.implicitWidth);
				}
				// O relogio nunca some, mas ocupa largura como qualquer
				// outro filho do Row.
				widths.push(clockModule.implicitWidth);
				let w = 0;
				for (let i = 0; i < widths.length; i++) {
					if (i > 0)
						w += rightRow.spacing;
					w += widths[i];
				}
				return w;
			}

			// Prioridade (o ultimo e o primeiro a sair): clock > bateria >
			// rede > volume > bluetooth > notificacoes > tray >
			// sysinfo > nightlight > TLP > brilho. Dentro da bandeja, os
			// itens saem do fim para o comeco.
			function hideSequence() {
				const seq = ["brightness", "tlp", "nightlight", "sysinfo"];
				for (let i = bar.trayEntries.length - 1; i >= 0; i--)
					seq.push("tray" + i);
				seq.push("notifications", "bluetooth", "volume",
					"network", "battery");
				return seq;
			}

			// Conjunto canonico: esconder sempre os N itens de menor
			// prioridade. Assim nao existe item visivel de prioridade
			// menor que um item escondido.
			function hiddenFromCount(k) {
				const seq = bar.hideSequence();
				const o = {};
				for (let i = 0; i < k && i < seq.length; i++)
					o[seq[i]] = true;
				return o;
			}

			function recomputeOverflow() {
				if (!bar.visible || bar.width <= 0)
					return;
				const base = bar.baseNoChevron;
				const baseChev = base - bar.chevronReserve;
				const allW = bar.clusterWidth({}, false);
				const current = bar.normalizedHidden();
				const seq = bar.hideSequence();

				// A contagem atual e a memoria da histerese; a identidade
				// dos itens e sempre recalculada pela prioridade.
				let k = 0;
				for (const key in current) {
					if (current[key])
						k++;
				}
				if (k > seq.length)
					k = seq.length;

				if (k === 0) {
					if (allW <= base) {
						bar.chevronShown = false;
						return;
					}
				} else {
					// 8px de folga: so volta tudo quando sobra espaco de
					// verdade, para nao piscar na borda.
					if (allW <= base - 8) {
						bar.hidden = ({});
						bar.chevronShown = false;
						bar.closeMenuIfHiddenChanged();
						return;
					}
				}

				// Esconde o proximo da fila ate caber. Ao aparecer o
				// primeiro escondido, o chevron passa a ocupar espaco.
				let h = bar.hiddenFromCount(k);
				while (k < seq.length
						&& bar.clusterWidth(h, k > 0)
							> (k > 0 ? baseChev : base)) {
					k++;
					h = bar.hiddenFromCount(k);
				}

				// Restaura da maior prioridade para a menor, um por vez,
				// exigindo os mesmos 8px de folga. Para na primeira falha:
				// pular para um item menor furaria a prioridade.
				while (k > 0) {
					const test = bar.hiddenFromCount(k - 1);
					const still = k > 1;
					const tw = bar.clusterWidth(test, still);
					const limit = (still ? baseChev : base) - 8;
					if (tw > limit)
						break;
					k--;
					h = test;
				}

				bar.hidden = h;
				bar.chevronShown = k > 0;
				bar.closeMenuIfHiddenChanged();
			}

			function scheduleRecompute() {
				if (!recomputeTimer.running)
					recomputeTimer.start();
			}

			// ------------------------------------------------------------------
			// Menu: contexto e detalhe (Option/Alt)
			// ------------------------------------------------------------------
			function closeMenu() {
				bar.menuOpen = false;
				bar.detailOpen = false;
				detailTimer.stop();
			}

			function showContext(anchorItem, items, title) {
				const p = anchorItem.mapToItem(bar.contentItem, 0, 0);
				detailTimer.stop();
				bar.menuX = p.x;
				bar.menuTitle = title || "";
				bar.menuItems = items;
				bar.menuWide = false;
				bar.menuHidden = bar.normalizedHidden();
				bar.detailOpen = false;
				bar.menuOpen = true;
			}

			function showDetail(anchorItem, title, rows) {
				const p = anchorItem.mapToItem(bar.contentItem, 0, 0);
				bar.menuX = p.x;
				bar.menuTitle = title || "";
				bar.menuItems = rows.map(r => ({
					label: r[0],
					value: r[1]
				}));
				bar.menuWide = true;
				bar.menuHidden = bar.normalizedHidden();
				bar.menuOpen = false;
				bar.detailOpen = true;
				detailTimer.restart();
			}

			function volumeMenu() {
				bar.showContext(volumeModule, [
					{ label: "Abrir pavucontrol",
						action: () => root.openPavucontrol() },
					{ label: root.muted ? "Desmutar" : "Mudo",
						action: () => root.toggleMute() }
				], "Volume");
			}

			function batteryMenu() {
				bar.showContext(batteryModule, [
					{ label: "Abrir detalhes da bateria",
						action: () => root.openPopup("battery") },
					{ label: "Alternar perfil de energia",
						action: () => root.toggleTlp() }
				], "Bateria");
			}

			function bluetoothMenu() {
				const ad = Bluetooth.defaultAdapter;
				bar.showContext(bluetoothModule, [
					{ label: "Abrir bluetoothctl",
						action: () => root.openBtctl() },
					{ label: ad && ad.enabled
							? "Desligar Bluetooth" : "Ligar Bluetooth",
						action: () => root.toggleBluetooth() }
				], "Bluetooth");
			}

			function clockMenu() {
				bar.showContext(clockModule, [
					{ label: "Abrir calendário",
						action: () => root.openPopup("calendar") },
					{ label: root.dnd
							? "Desativar Não Perturbe"
							: "Ativar Não Perturbe",
						action: () => root.toggleDnd() }
				], "Relógio");
			}

			function networkMenu() {
				bar.showContext(netModule, [
					{ label: "Abrir nmtui",
						action: () => root.openNmtui() },
					{ label: "Detalhes da conexão",
						action: () => bar.showDetail(netModule,
							"Rede", root.detailNetwork()) }
				], "Rede");
			}

			function notificationsMenu() {
				bar.showContext(notificationsModule, [
					{ label: "Limpar notificações",
						action: () => popupShell.limparNotificacoes() },
					{ label: root.dnd
							? "Desativar Não Perturbe"
							: "Ativar Não Perturbe",
						action: () => root.toggleDnd() }
				], "Notificações");
			}

			function tlpMenu() {
				bar.showContext(tlpModule, [
					{ label: "Alternar perfil de energia",
						action: () => root.toggleTlp() },
					{ label: "Abrir detalhes da bateria",
						action: () => root.openPopup("battery") }
				], "Energia");
			}

			function brightnessMenu() {
				bar.showContext(brightnessModule, [
					{ label: "Abrir controle de brilho",
						action: () => root.openPopup("brightness") },
					{ label: "Detalhes",
						action: () => bar.showDetail(brightnessModule,
							"Brilho", root.detailBrightness()) }
				], "Brilho");
			}

			function nightlightMenu() {
				bar.showContext(nightlightModule, [
					{ label: root.nightClass === "on"
							? "Desligar night light"
							: "Ligar night light",
						action: () => root.toggleNightlight() },
					{ label: "Detalhes",
						action: () => bar.showDetail(nightlightModule,
							"Night light", root.detailNightlight()) }
				], "Night light");
			}

			function sysinfoMenu() {
				bar.showContext(sysinfoModule, [
					{ label: "Abrir recursos",
						action: () => root.openPopup("resources") },
					{ label: "Detalhes",
						action: () => bar.showDetail(sysinfoModule,
							"Recursos", root.detailSysinfo()) }
				], "Recursos");
			}

			function trayRank(item) {
				const arr = bar.trayEntries;
				for (let i = 0; i < arr.length; i++) {
					if (arr[i] === item)
						return i;
					if (item && arr[i].id !== undefined
							&& arr[i].id === item.id)
						return i;
				}
				return -1;
			}

			function activateTray(it) {
				if (!it)
					return;
				if (it.onlyMenu && it.hasMenu) {
					const p = chevron.mapToItem(bar.contentItem, 0, 0);
					it.display(bar.contentItem, p.x, root.barHeight);
				} else {
					it.activate();
				}
			}

			function overflowItems() {
				const out = [];
				for (let i = bar.trayShown; i < bar.trayEntries.length; i++) {
					const it = bar.trayEntries[i];
					out.push({
						image: it.icon || "",
						label: it.title || it.tooltipTitle || it.id || "Item",
						action: () => bar.activateTray(it)
					});
				}
				function addHidden(key, glyph, label, action) {
					if (bar.hidden[key])
						out.push({ glyph: glyph, label: label,
							action: action });
				}
				addHidden("network", root.netKind === "wifi" ? "\uf1eb"
					: (root.netKind === "eth" ? "\uf6ff" : "⚠"),
					"Rede", () => root.openNmtui());
				addHidden("volume", root.volumeIcon(), "Volume",
					() => root.openPopup("volume"));
				addHidden("brightness", root.brightIcon(), "Brilho",
					() => root.openPopup("brightness"));
				addHidden("battery", root.bateriaIcone(root.batPct),
					"Bateria", () => root.openPopup("battery"));
				addHidden("bluetooth", root.btText, "Bluetooth",
					() => root.openPopup("bluetooth"));
				addHidden("notifications", "\ueaa2", "Notificações",
					() => root.openPopup("notification"));
				addHidden("sysinfo", root.sysText, "Recursos",
					() => root.openPopup("resources"));
				addHidden("nightlight", "\uf186", "Night light",
					() => root.toggleNightlight());
				addHidden("tlp", root.tlpText, "Perfil de energia",
					() => root.openPopup("battery"));
				return out;
			}

			function openOverflowMenu() {
				const items = bar.overflowItems();
				if (items.length === 0)
					return;
				const p = chevron.mapToItem(bar.contentItem, 0, 0);
				bar.menuX = p.x;
				bar.menuTitle = "Itens ocultos";
				bar.menuItems = items;
				bar.menuWide = false;
				bar.menuHidden = bar.normalizedHidden();
				bar.detailOpen = false;
				bar.menuOpen = true;
			}

			Timer {
				id: recomputeTimer
				interval: 40
				onTriggered: bar.recomputeOverflow()
			}

			Timer {
				id: detailTimer
				interval: 6000
				onTriggered: bar.closeMenu()
			}

			Component.onCompleted: bar.scheduleRecompute()
			onWidthChanged: bar.scheduleRecompute()
			onVisibleChanged: {
				if (visible)
					bar.scheduleRecompute();
				else
					bar.closeMenu();
			}

			// Cinza translucido de 30%, o mesmo rgba(0,0,0,0.3) da
			// waybar: mantem o papel de parede visivel e segura o
			// contraste do texto.
			Rectangle {
				anchors.fill: parent
				color: Theme.barBackground
				focus: root.kbdMode
				Keys.onPressed: (e) => root.kbdKey(e)
				// MouseArea so de hover: NoButton deixa os cliques
				// passarem para os modulos. HoverHandler nao recebia os
				// eventos nesta layer surface.
				MouseArea {
					anchors.fill: parent
					hoverEnabled: true
					acceptedButtons: Qt.NoButton
					onExited: {
						if (bar.hasFs)
							root.setRevealed(bar.screen.name, false);
					}
				}
			}

			// ---------------- esquerda: workspaces ----------------
			Row {
				id: wsRow
				anchors.left: parent.left
				anchors.leftMargin: root.barMargin
				anchors.verticalCenter: parent.verticalCenter
				spacing: 4
				onWidthChanged: bar.scheduleRecompute()

				Repeater {
					model: Hyprland.workspaces

					delegate: Rectangle {
						required property var modelData

						// Cada monitor mostra so os seus workspaces. O
						// HyprlandWorkspace carrega o monitor dono.
						visible: modelData.id > 0 && modelData.monitor
							&& modelData.monitor.name === bar.screen.name
						width: wsLabel.implicitWidth + 14
						height: 18
						radius: 5
						color: modelData.active ? root.pillActive
							: "transparent"

						Text {
							id: wsLabel
							anchors.centerIn: parent
							text: modelData.name || modelData.id
							color: modelData.active ? root.fg : root.dim
							font.family: root.textFont
							font.pixelSize: 14
						}

						MouseArea {
							anchors.fill: parent
							cursorShape: Qt.PointingHandCursor
							onClicked: modelData.activate()
						}
					}
				}
			}


			// ---------------- centro: icone + titulo da janela ----------------
			// Equivale ao hyprland/window com icon: true da waybar: icone
			// do tema pelo appId, 16px, e o titulo ao lado.
			Item {
				id: titleBox
				anchors.centerIn: parent
				// Largura natural do conteudo, limitada a 620px para nao
				// invadir os clusters laterais. Medir os clusters aqui
				// fechava ciclo com rightRow e zerava a caixa.
				width: Math.min(bar.titleNaturalWidth, 620)
				height: 20
				clip: true

				Row {
					id: titleRow
					anchors.verticalCenter: parent.verticalCenter
					spacing: 6
					onImplicitWidthChanged: bar.scheduleRecompute()

					Image {
						id: titleIcon
						visible: root.activeClass !== ""
						width: 16
						height: 16
						source: root.activeClass !== ""
							? Quickshell.iconPath(root.appIconName()) : ""
						sourceSize.width: 16
						sourceSize.height: 16
						fillMode: Image.PreserveAspectFit
					}

					Text {
						id: titleText
						width: Math.min(implicitWidth, 600,
							Math.max(0, titleBox.width
								- (titleIcon.visible
									? titleIcon.width + titleRow.spacing : 0)))
						text: root.activeTitle
						color: root.fg
						font.family: root.textFont
						font.pixelSize: 14
						elide: Text.ElideRight
						// titleRow so ve a largura ja truncada; o tamanho
						// natural do texto e que muda titleNaturalWidth e
						// precisa reagendar o overflow.
						onImplicitWidthChanged: bar.scheduleRecompute()
					}
				}
			}

			// ---------------- direita ----------------
			// O cluster direito nunca perde item em silencio: o que nao
			// cabe vira linha do menu do chevron. O estado (hidden,
			// trayShown) e local desta janela, entao cada monitor decide
			// pelo proprio width -- nada de singleton global.
			Row {
				id: rightRow
				anchors.right: parent.right
				anchors.rightMargin: root.barMargin
				anchors.verticalCenter: parent.verticalCenter
				spacing: 8

				// chevron do overflow, na borda esquerda do cluster
				BarModule {
					id: chevron
					label: "Mais itens"
					visible: bar.chevronShown
					// Com o menu aberto, a janela dele cobre a barra: o
					// clique fecha por fora e nao chega neste handler,
					// entao aqui so existe "abrir".
					onClicked: bar.openOverflowMenu()
					Text {
						text: "»"
						color: root.fg
						font.family: root.textFont
						font.pixelSize: 16
						verticalAlignment: Text.AlignVCenter
					}
				}

				// tray (16pt por icone, como a HIG)
				Row {
					id: trayRow
					spacing: 2
					visible: bar.trayShown > 0

					Repeater {
						model: SystemTray.items
						onCountChanged: bar.scheduleRecompute()

						delegate: Item {
							id: trayItem
							required property var modelData
							// EasyEffects fica fora da bandeja: o popup do
							// equalizador e a interface. Casa por id, titulo,
							// tooltip ou caminho do icone. Invisivel em um Row
							// nao ocupa espaco nem spacing, entao nao sobra buraco.
							readonly property bool oculto: /easyeffects/i.test(
								[modelData.id, modelData.title,
								modelData.tooltipTitle, modelData.icon].join(" "))
							// Posicao entre os itens visiveis (sem o
							// EasyEffects), para o corte do overflow ser
							// sempre do fim para o comeco.
							readonly property int rank: bar.trayRank(modelData)
							visible: !oculto && rank >= 0 && rank < bar.trayShown
							width: 18
							height: 20

							Image {
								anchors.centerIn: parent
								width: 16
								height: 16
								source: modelData.icon
								sourceSize.width: 16
								sourceSize.height: 16
								fillMode: Image.PreserveAspectFit
							}

							// Menu nativo do SNI. `display()` abre o menu do
							// proprio app na posicao do icone; sem isto os
							// itens so-de-menu (Discord, Steam) nao faziam
							// nada no clique.
							MouseArea {
								anchors.fill: parent
								cursorShape: Qt.PointingHandCursor
								acceptedButtons: Qt.LeftButton | Qt.RightButton
								onClicked: (mouse) => {
									bar.closeMenu();
									const p = trayItem.mapToItem(bar.contentItem, 0,
										trayItem.height);
									if (mouse.button === Qt.RightButton) {
										if (modelData.hasMenu)
											modelData.display(bar.contentItem, p.x, p.y);
										else
											modelData.secondaryActivate();
										return;
									}
									if (modelData.onlyMenu && modelData.hasMenu)
										modelData.display(bar.contentItem, p.x, p.y);
									else
										modelData.activate();
								}
							}
						}
					}
				}

				// TEMP TEST ONLY: spacer para forcar overflow no teste
				Item {
					width: 700
					height: 1
				}

				// rede
				BarModule {
					id: netModule
					label: "Rede"
					visible: !bar.hidden["network"]
					onImplicitWidthChanged: bar.scheduleRecompute()
					onClicked: (mouse) => {
						bar.closeMenu();
						if (mouse.modifiers & Qt.AltModifier)
							bar.showDetail(netModule, "Rede", root.detailNetwork());
						else if (mouse.button === Qt.RightButton)
							bar.networkMenu();
						else
							root.openNmtui();
					}
					IconText {
						text: root.netKind === "wifi" ? "\uf1eb"
							: (root.netKind === "eth" ? "\uf6ff" : "⚠")
					}
					BarText {
						visible: root.netLabel !== ""
						text: root.netLabel
					}
				}

				// volume
				BarModule {
					id: volumeModule
					label: "Volume"
					visible: !bar.hidden["volume"]
					onImplicitWidthChanged: bar.scheduleRecompute()
					onClicked: (mouse) => {
						bar.closeMenu();
						if (mouse.modifiers & Qt.AltModifier)
							bar.showDetail(volumeModule, "Áudio",
								root.detailAudio());
						else if (mouse.button === Qt.RightButton)
							bar.volumeMenu();
						else
							root.openPopup("volume");
					}
					onWheeled: (wheel) => {
						root.bumpVolume(wheel.angleDelta.y > 0 ? 0.02 : -0.02);
					}
					IconText {
						text: root.volumeIcon()
					}
					BarText {
						text: root.muted ? "mudo" : root.volumePct + "%"
					}
				}

				// brilho
				BarModule {
					id: brightnessModule
					label: "Brilho"
					visible: !bar.hidden["brightness"]
					onImplicitWidthChanged: bar.scheduleRecompute()
					onClicked: (mouse) => {
						bar.closeMenu();
						if (mouse.modifiers & Qt.AltModifier)
							bar.showDetail(brightnessModule, "Brilho",
								root.detailBrightness());
						else if (mouse.button === Qt.RightButton)
							bar.brightnessMenu();
						else
							root.openPopup("brightness");
					}
					onWheeled: (wheel) => {
						root.bumpBrightness(wheel.angleDelta.y > 0);
					}
					IconText { text: root.brightIcon() }
					BarText {
						visible: root.brightPct >= 0
						text: root.brightPct + "%"
					}
				}

				// bateria (verde enquanto carrega, como no macOS)
				BarModule {
					id: batteryModule
					label: "Bateria"
					visible: !bar.hidden["battery"]
					onImplicitWidthChanged: bar.scheduleRecompute()
					onClicked: (mouse) => {
						bar.closeMenu();
						if (mouse.modifiers & Qt.AltModifier)
							bar.showDetail(batteryModule, "Bateria",
								root.detailBattery());
						else if (mouse.button === Qt.RightButton)
							bar.batteryMenu();
						else
							root.openPopup("battery");
					}
					IconText {
						text: root.bateriaIcone(root.batPct)
						color: root.charging ? Theme.success
							: (root.batPct >= 0 && root.batPct < 15
								? Theme.danger : root.fg)
					}
					BarText {
						visible: root.batPct >= 0
						text: root.batPct + "%"
						color: root.charging ? Theme.success
							: (root.batPct >= 0 && root.batPct < 15
								? Theme.danger : root.fg)
					}
				}

				// bluetooth
				BarModule {
					id: bluetoothModule
					label: "Bluetooth"
					visible: !bar.hidden["bluetooth"]
					onImplicitWidthChanged: bar.scheduleRecompute()
					onClicked: (mouse) => {
						bar.closeMenu();
						if (mouse.modifiers & Qt.AltModifier)
							bar.showDetail(bluetoothModule, "Bluetooth",
								root.detailBluetooth());
						else if (mouse.button === Qt.RightButton)
							bar.bluetoothMenu();
						else
							root.openPopup("bluetooth");
					}
					IconText {
						text: root.btText
						color: root.btClass === "bt-off"
							? Theme.barTextFaded : root.fg
					}
				}

				// notificacoes
				BarModule {
					id: notificationsModule
					label: "Notificacoes"
					visible: !bar.hidden["notifications"]
					onImplicitWidthChanged: bar.scheduleRecompute()
					onClicked: (mouse) => {
						bar.closeMenu();
						if (mouse.modifiers & Qt.AltModifier)
							bar.showDetail(notificationsModule,
								"Notificações",
								[["Não Perturbe", root.dnd
									? "ativado" : "desativado"]]);
						else if (mouse.button === Qt.RightButton)
							bar.notificationsMenu();
						else
							root.openPopup("notification");
					}
					IconText { text: "\ueaa2" }
				}

				// sysinfo
				BarModule {
					id: sysinfoModule
					label: "Recursos"
					visible: !bar.hidden["sysinfo"]
					onImplicitWidthChanged: bar.scheduleRecompute()
					onClicked: (mouse) => {
						bar.closeMenu();
						if (mouse.modifiers & Qt.AltModifier)
							bar.showDetail(sysinfoModule, "Recursos",
								root.detailSysinfo());
						else if (mouse.button === Qt.RightButton)
							bar.sysinfoMenu();
						else
							root.openPopup("resources");
					}
					IconText {
						text: root.sysText
						color: root.sysColor()
					}
				}

				// nightlight
				BarModule {
					id: nightlightModule
					label: "Luz noturna"
					visible: !bar.hidden["nightlight"]
					onImplicitWidthChanged: bar.scheduleRecompute()
					onClicked: (mouse) => {
						bar.closeMenu();
						if (mouse.modifiers & Qt.AltModifier)
							bar.showDetail(nightlightModule, "Night light",
								root.detailNightlight());
						else if (mouse.button === Qt.RightButton)
							bar.nightlightMenu();
						else
							root.toggleNightlight();
					}
					IconText {
						// Lua, e nao o texto do script: o nightlight.sh
						// devolve o mesmo \uf185 do brilho.
						text: "\uf186"
						color: root.nightClass === "on" ? Theme.barNight : root.fg
					}
				}

				// TLP
				BarModule {
					id: tlpModule
					label: "TLP"
					visible: !bar.hidden["tlp"]
					onImplicitWidthChanged: bar.scheduleRecompute()
					onClicked: (mouse) => {
						bar.closeMenu();
						if (mouse.modifiers & Qt.AltModifier)
							bar.showDetail(tlpModule, "Energia",
								root.detailTlp());
						else if (mouse.button === Qt.RightButton)
							bar.tlpMenu();
						else
							root.openPopup("battery");
					}
					IconText {
						text: root.tlpText
						color: root.tlpClass === "switching"
							? Theme.barTextMuted : root.fg
					}
				}

				// relogio
				BarModule {
					id: clockModule
					label: "Relogio"
					onImplicitWidthChanged: bar.scheduleRecompute()
					onClicked: (mouse) => {
						bar.closeMenu();
						if (mouse.modifiers & Qt.AltModifier)
							bar.showDetail(clockModule, "Relógio",
								root.detailClock());
						else if (mouse.button === Qt.RightButton)
							bar.clockMenu();
						else
							root.openPopup("calendar");
					}
					BarText {
						text: root.clockText
						color: root.dnd ? Theme.barTextFaded : root.fg
					}
				}
			}

			// ------------------------------------------------------------------
			// Menu do chevron e menus de contexto (uma janela por monitor)
			// ------------------------------------------------------------------
			// Mesma linguagem do PopupShell: fundo Theme.background, raio
			// 14, borda Theme.border e sombra RetangularShadow com 34px de
			// folga. A janela comeca no topo e a caixa fica 10px abaixo da
			// barra, como os popups existentes.
			PanelWindow {
				id: menuWin
				screen: bar.screen
				visible: bar.visible && (bar.menuOpen || bar.detailOpen)
				exclusionMode: ExclusionMode.Ignore
				// Overlay de tela cheia enquanto aberto: clique em
				// qualquer lugar fora da caixa fecha. O grab do
				// hyprland_focus_grab_v1 disparava "cleared" no proprio
				// frame de abertura e fechava o menu na hora.
				anchors {
					top: true
					left: true
					right: true
					bottom: true
				}
				color: "transparent"

				// Teclado so enquanto o menu existe: o Esc fecha a
				// janela e, com ela, os cartoes de detalhe. Fora isso o
				// foco volta para a janela ativa.
				focusable: true
				WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive


				// O grab entrega o teclado a esta janela; o foco fica
				// neste item para o Esc chegar ao handler.
				Item {
					anchors.fill: parent
					focus: true
					Keys.onEscapePressed: {
						bar.closeMenu();
					}
				}

				// Clique fora da caixa fecha. Cobre a barra tambem: o
				// primeiro clique fecha o menu, como no macOS.
				MouseArea {
					anchors.fill: parent
					acceptedButtons: Qt.LeftButton | Qt.RightButton
					onClicked: bar.closeMenu()
				}

				Item {
					id: menuWrap
					readonly property int pad: 34
					width: menuBox.width + pad * 2
					height: menuBox.height + pad * 2
					x: Math.max(8, Math.min(menuWin.width - menuBox.width
						- pad - 8, bar.menuX - pad))
					y: 0

					RectangularShadow {
						anchors.fill: menuBox
						radius: menuBox.radius
						blur: 26
						offset: Qt.vector2d(0, 8)
						color: Theme.scrim
					}

					Rectangle {
						id: menuBox
						x: menuWrap.pad
						y: menuWrap.pad
						width: bar.menuWide ? 340 : 232
						height: 12 + (bar.menuTitle !== "" ? 24 : 0)
							+ bar.menuItems.length * 30
						radius: 14
						color: Theme.background
						border.width: 1
						border.color: Theme.border

						MouseArea {
							anchors.fill: parent
							acceptedButtons: Qt.AllButtons
						}

						Column {
							anchors.fill: parent
							anchors.margins: 6
							spacing: 0

							Text {
								visible: bar.menuTitle !== ""
								height: visible ? 24 : 0
								width: parent.width
								leftPadding: 8
								text: bar.menuTitle
								color: Theme.textMuted
								font.family: root.textFont
								font.pixelSize: 10
								verticalAlignment: Text.AlignVCenter
								elide: Text.ElideRight
							}

							Repeater {
								model: bar.menuItems

								delegate: Item {
									required property var modelData
									width: parent ? parent.width : 0
									height: 30

									Rectangle {
										anchors.fill: parent
										anchors.margins: 1
										radius: 7
										color: rowMa.containsMouse
											&& modelData.action
											? Theme.surfaceHover : "transparent"
									}

									RowLayout {
										anchors.fill: parent
										anchors.leftMargin: 8
										anchors.rightMargin: 8
										spacing: 8

										Item {
											visible: (modelData.image !== undefined
												&& modelData.image !== "")
												|| (modelData.glyph !== undefined
													&& modelData.glyph !== "")
											Layout.preferredWidth: 18
											Layout.preferredHeight: 18
											Layout.alignment: Qt.AlignVCenter

											Image {
												anchors.centerIn: parent
												visible: modelData.image !== undefined
													&& modelData.image !== ""
												source: modelData.image || ""
												width: 16
												height: 16
												sourceSize.width: 16
												sourceSize.height: 16
												fillMode: Image.PreserveAspectFit
											}

											Text {
												anchors.centerIn: parent
												visible: !(modelData.image !== undefined
													&& modelData.image !== "")
												text: modelData.glyph || ""
												color: Theme.textSecondary
												font.family: root.iconFont
												font.pixelSize: 14
											}
										}

										Text {
											Layout.fillWidth: true
											Layout.alignment: Qt.AlignVCenter
											text: modelData.label
											color: Theme.text
											font.family: root.textFont
											font.pixelSize: 13
											elide: Text.ElideRight
										}

										Text {
											visible: modelData.value !== undefined
												&& modelData.value !== ""
											Layout.preferredWidth: Math.min(
												implicitWidth, 210)
											Layout.alignment: Qt.AlignVCenter
											text: modelData.value || ""
											color: Theme.textSecondary
											font.family: root.textFont
											font.pixelSize: 12
											elide: Text.ElideRight
										}
									}

									MouseArea {
										id: rowMa
										anchors.fill: parent
										enabled: modelData.action !== undefined
										hoverEnabled: modelData.action !== undefined
										cursorShape: Qt.PointingHandCursor
										onClicked: {
											const act = modelData.action;
											bar.closeMenu();
											if (act)
												act();
										}
									}
								}
							}
						}
					}
				}
			}
		}
	}

	// Popup e notificacoes no MESMO processo da barra: um runtime Qt
	// so, em vez de dois processos. O config `popup` continua no disco
	// como fallback.
	PopupShell {
		id: popupShell
	}

}
