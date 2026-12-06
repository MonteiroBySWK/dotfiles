import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Controls.Basic
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Widgets
import Quickshell.Bluetooth

/*
 * quickshell/popup/shell.qml — popup de controle arrastável
 *
 * Dois popups: clique no ícone de volume abre o de volume, clique no de
 * brilho abre o de brilho. O arrasto é o caminho rápido; no volume há um
 * botão para o controle completo (pavucontrol), que é onde se troca de
 * aparelho.
 *
 * O waybar chama isto por IPC:
 *     qs ipc call control showVolume
 *     qs ipc call control showBrightness
 *
 * API conferida no fonte antes de escrever:
 *   - IpcHandler exige tipo de retorno explicito, senao a funcao nem e
 *     registrada (src/io/ipchandler.hpp)
 *   - Process.command e array, sem shell; usar ["sh","-c",...] quando
 *     precisar (src/io/process.hpp)
 *   - stdout entra por StdioCollector, com text e onStreamFinished
 *   - Quickshell.screens devolve os monitors (src/windowmanager/test/manual)
 */

Scope {
	id: root

	// 0 = fechado, 1 = volume, 2 = brilho, 3 = calendario, 4 = recursos
	property int mode: 0

	// Onde abrir. Negativo = centrado na tela, que e o fallback quando o
	// popup e aberto por tecla e nao por clique. Vem do cursor no momento
	// do clique, via hyprctl cursorpos.
	property real popX: -1

	// Em qual tela o popup vai aparecer. A posicao do cursor chega em
	// coordenada global, e as telas podem ter x negativo -- o monitor a
	// esquerda deste setup comeca em -1920. Sem converter, o popup iria
	// para a borda da tela errada.
	readonly property var telaAtual: {
		for (const s of Quickshell.screens) {
			if (popX >= s.x && popX < s.x + s.width)
				return s;
		}
		return Quickshell.screens[0];
	}

	// Cursor na coordenada local da tela do popup.
	readonly property real localX: popX === -1 ? -1 : popX - telaAtual.x

	// Tela do CURSOR, nao da tela do popup. O toast nao tem clique: ele
	// aparece sozinho quando a notificacao chega, entao nao ha popX para
	// deduzir a tela. Sem isto ele sai sempre na tela padrao, que pode nao
	// ser a que a pessoa esta olhando.
	property var telaDoCursor: Quickshell.screens.length > 0
		? Quickshell.screens[0] : null

	property real brightness: 0

	// Lista de aparelhos, do list-devices.sh. Cada sink/source tem volume e
	// mute proprios -- e por isso que o popup do ironbar mostrava um slider
	// por app. Aqui a lista vem inteira e o padrao e marcado.
	property var sinks: []
	property var sources: []
	// Modelos estáveis para a view (mesmo motivo de resModel/btModel:
	// array novo a cada leitura recriava delegate em plena incubação e
	// derrubava o QmlModels no Qt 6.12). O array continua como cache de
	// dados; a view lê o ListModel, sincronizado por syncDevices().
	ListModel {
		id: sinksModel
	}
	ListModel {
		id: micModel
	}

	function syncDevices() {
		// Sinks: esqueleto por nome; valores atualizados no lugar.
		let mesmo = sinksModel.count === root.sinks.length;
		if (mesmo) {
			for (let i = 0; i < root.sinks.length; i++) {
				if (sinksModel.get(i).entry.name !== root.sinks[i].name) {
					mesmo = false;
					break;
				}
			}
		}
		if (!mesmo) {
			sinksModel.clear();
			for (const s of root.sinks)
				sinksModel.append({ entry: s });
		} else {
			for (let i = 0; i < root.sinks.length; i++)
				sinksModel.setProperty(i, "entry", root.sinks[i]);
		}
		// Mic: 0 ou 1 linha (running, senao default).
		let alvo = null;
		if (root.micInUse) {
			alvo = root.sources.find(s => s.running)
				|| root.sources.find(s => s.default) || null;
		}
		const tem = micModel.count > 0 ? micModel.get(0).entry : null;
		const mesmoMic = (tem === null && alvo === null)
			|| (tem !== null && alvo !== null && tem.name === alvo.name);
		if (!mesmoMic) {
			micModel.clear();
			if (alvo)
				micModel.append({ entry: alvo });
		} else if (alvo) {
			micModel.setProperty(0, "entry", alvo);
		}
	}
	// O macOS so mostra o microfone com o ponto laranja quando ele esta em
	// uso; em repouso ele some. Mesma regra aqui.
	property bool micInUse: false

	// ------------------------------------------------------------------
	// Leitura dos aparelhos
	// ------------------------------------------------------------------
	// Roda UMA vez por notificacao, nao em laco. Um hyprctl por
	// notificacao e irrelevante; um hyprctl por quadro seria um processo a
	// mais o tempo todo.
	Process {
		id: cursorProc
		command: ["hyprctl", "-j", "cursorpos"]
		running: false

		stdout: StdioCollector {
			id: cursorOut
			onStreamFinished: {
				try {
					const c = JSON.parse(cursorOut.text);
					const x = c.x !== undefined ? c.x : 0;
					const y = c.y !== undefined ? c.y : 0;
					for (const s of Quickshell.screens) {
						if (x >= s.x && x < s.x + s.width
								&& y >= s.y && y < s.y + s.height) {
							root.telaDoCursor = s;
							return;
						}
					}
				} catch (e) {
					// hyprctl fora do ar: fica na tela padrao, que e
					// o mesmo comportamento de antes.
				}
			}
		}
	}

	// Le a bateria. Caminho absoluto: o cwd do quickshell nao e o
	// ~/.config, e com caminho relativo o processo falhava em silencio --
	// o painel abria sem nenhuma linha.
	// A busca e um comando bloqueante: bluetoothctl fica rodando ate o
	// tempo acabar. O script so dispara e sai; os aparelhos novos chegam
	// pelo modulo, que le o BlueZ direto.
	Process {
		id: scanProc
		command: ["/home/monteiro/.config/quickshell/popup/bt-scan.sh", "12"]
		running: false
		onExited: {
			root.btEscaneando = false;
			// A busca pode ter trazido alguem novo; rele a lista.
			root.syncBt();
		}
	}

	// Enquanto o painel esta aberto, re-le a lista de tempos em tempos.
	// Conectar e desconectar sao assincronos: o estado so muda quando o
	// BlueZ responde, as vezes segundos depois do clique.
	Timer {
		id: btTimer
		interval: 1500
		repeat: true
		running: false
		onTriggered: root.syncBt()
	}

	Process {
		id: readBatteryProc
		command: ["/home/monteiro/.config/quickshell/popup/battery.sh"]
		running: false

		stdout: StdioCollector {
			id: batteryOut
			onStreamFinished: {
				try {
					root.bateria = JSON.parse(batteryOut.text);
				} catch (e) {
					// JSON quebrado nao pode limpar o painel que ja
					// esta na tela; o erro vai para o log e o painel
					// segue com o que tinha.
					console.warn("battery.sh devolveu JSON invalido:", e);
				}
			}
		}
	}

	// Aplica o perfil escolhido. Separado da leitura: um `running` so,
	// com o argumento trocado, daria condicao de corrida entre dois
	// cliques seguidos -- o segundo comecaria antes do primeiro acabar.
	Process {
		id: applyPerfilProc
		property string perfil: ""
		command: ["/home/monteiro/.config/quickshell/popup/tlp-apply.sh", perfil]
		running: false

		stdout: StdioCollector {
			id: applyOut
			onStreamFinished: {
				try {
					const r = JSON.parse(applyOut.text);
					if (!r.ok)
						console.warn("TLP recusou:", r.erro);
				} catch (e) {
					console.warn("tlp-apply.sh devolveu JSON invalido:", e);
				}
				root.aplicandoPerfil = false;
				root.readBattery();
			}
		}
	}

	Process {
		id: readDevices
		// Caminho absoluto: o cwd do quickshell nao e o ~/.config, e com
		// caminho relativo o processo falhava em silencio -- o popup abria
		// vazio, sem nenhuma linha.
		command: ["/home/monteiro/.config/quickshell/popup/list-devices.sh"]
		running: true

		stdout: StdioCollector {
			id: devicesOut
			onStreamFinished: {
				try {
					const d = JSON.parse(devicesOut.text);
					root.sinks = d.sinks || [];
					root.sources = d.sources || [];
					root.micInUse = !!d.micInUse;
					root.syncDevices();
				} catch (e) {
					// Deixa a lista como esta: um JSON quebrado nao deve
					// apagar o que ja estava na tela.
					console.warn("list-devices.sh devolveu JSON invalido:", e);
				}
			}
		}
	}

	function refreshDevices() {
		// Single-flight: se ainda esta rodando, nao mata no meio (gerava
		// stdout truncado e JSON invalido). O resultado chega e atualiza.
		if (readDevices.running)
			return;
		readDevices.running = true;
	}

	// ------------------------------------------------------------------
	// Escrita por aparelho
	// ------------------------------------------------------------------
	// wpctl, por ID, e nao mais pactl por nome.
	//
	// Antes era pactl porque o wpctl exige numero e a lista trazia nome:
	//   wpctl set-volume bluez_output.01_92_25_21_0D_0D.1 55%
	//   -> Error: 'bluez_output...' is not a valid number
	// Agora o list-devices.sh traz o id do PipeWire junto, entao o
	// impasse acabou. E o bonus do wpctl e o subcomando ser o mesmo para
	// sink e source: o pactl separa set-sink-volume de set-source-volume,
	// e o wpctl nao tem essa distincao -- um parametro a menos para errar.
	//
	// Atencao: o id do wpctl NAO e o indice do pactl. O mesmo aparelho
	// aparece como 62 no `pactl list sinks` e 45 no `wpctl status`. Sao
	// duas contagens diferentes; misturar as duas devolve
	// "not a valid number".
	Process {
		id: writeDevice

		function setVolume(id, v) {
			// Sem id nao ha para onde escrever: o mapa nome->id do
			// script falhou para este aparelho. Melhor nao fazer nada
			// do que mandar "null" para o wpctl.
			if (id === undefined || id === null)
				return;
			writeDevice.command = ["wpctl", "set-volume",
				String(id), Math.round(v) + "%"];
			writeDevice.running = false;
			writeDevice.running = true;
		}

		// toggle em vez de 0/1: ambos aceitam "toggle", e assim nao preciso
		// saber o estado atual no QML, que pode estar velho.
		function setMute(id) {
			// Sem id nao ha para onde escrever: o mapa nome->id do
			// script falhou para este aparelho. Melhor nao fazer nada
			// do que mandar "null" para o wpctl.
			if (id === undefined || id === null)
				return;
			writeDevice.command = ["wpctl", "set-mute",
				String(id), "toggle"];
			writeDevice.running = false;
			writeDevice.running = true;
		}

		function setDefault(id) {
			// Sem id nao ha para onde escrever: o mapa nome->id do
			// script falhou para este aparelho. Melhor nao fazer nada
			// do que mandar "null" para o wpctl.
			if (id === undefined || id === null)
				return;
			writeDevice.command = ["wpctl", "set-default",
				String(id)];
			writeDevice.running = false;
			writeDevice.running = true;
		}

		onExited: root.refreshDevices();
	}

	// Calendario: mes visivel, e o dia de hoje separado. "Hoje" tem de ser
	// fixo no instante em que o popup abre -- se fosse uma funcao lida a
	// cada reavaliacao, virar o mes mudaria o dia de referencia junto.
	property int calYear: 0
	property int calMonth: 0
	// Aba do hub do relogio: 0 calendario, 1 notificacoes.
	property int calTab: 0

	function calToday() {
		const d = new Date();
		return [d.getDate(), d.getMonth(), d.getFullYear()];
	}

	// Grade do mes: null nos lugares vazios do comeco e do fim, para o dia
	// 1 cair na coluna certa sem posicao manual.
	function calGrid() {
		const primeiro = new Date(calYear, calMonth, 1);
		// getDay() comeca no domingo; a grade comeca na segunda, como no
		// macOS e no calendario do GNOME.
		const vazios = (primeiro.getDay() + 6) % 7;
		const dias = new Date(calYear, calMonth + 1, 0).getDate();
		const celulas = [];
		for (let i = 0; i < vazios; i++)
			celulas.push(null);
		for (let d = 1; d <= dias; d++)
			celulas.push(d);
		while (celulas.length % 7 !== 0)
			celulas.push(null);
		return celulas;
	}

	readonly property var calCells: calGrid()

	// Qt.formatDate segue o locale do sistema, que nesta maquina e C e
	// devolve "October de 2026". A lista e escrita a mao.
	readonly property var meses: ["janeiro", "fevereiro", "marco", "abril",
		"maio", "junho", "julho", "agosto", "setembro", "outubro",
		"novembro", "dezembro"]

	// Notificacoes: servico NATIVO do quickshell. Ele se registra em
	// org.freedesktop.Notifications e sinaliza cada notificacao recebida.
	//
	// O mako saiu do autostart: ocupava o mesmo nome no DBus e nao deixava
	// o quickshell registrar. As teclas de volume nao dependiam dele --
	// elas vao pelo swayosd-client.
	//
	// A lista e NOSSA, alimentada pelo sinal, e nao o trackedNotifications
	// do servico. Medido no quickshell 0.3.2: o sinal dispara e a
	// notificacao chega, mas trackedNotifications fica vazio -- tanto sem
	// keepOnReload quanto com ele. A fonte so devolve o modelo quando o
	// servico fica "live", o que nao acontece aqui. Depender dele daria um
	// painel permanentemente vazio.
	property var notificacoes: []
	// DND da barra (singleton). Ligado, a notificacao continua
	// entrando na lista, mas nao vira toast.
	readonly property bool dnd: Dnd.enabled
	property int notifLimite: 30

	// Toast: a janela que ANUNCIA a notificacao assim que ela chega.
	//
	// Com o mako fora, sem isto a notificacao so aparecia se a pessoa
	// abrisse o painel e olhasse -- existia mas nao se anunciava. E o que
	// o mako fazia, agora sem daemon externo.
	property var toasts: []

	// Modelos estaveis para as views (mesmo motivo de resModel: trocar o
	// array inteiro a cada notificacao recriava delegates em plena
	// incubacao e derrubava o QmlModels no Qt 6.12).
	//
	// ATENCAO: ListModel so guarda dados simples. Notification e QObject,
	// e um QObject dentro de ListModel vira null (era a causa do toast
	// desenhado torto: "Cannot read property 'appName' of null"). A linha
	// guarda so campos puros + o id; o objeto vivo fica em notifByNid,
	// usado por dismiss() e invoke().
	ListModel {
		id: notifModel
	}
	ListModel {
		id: toastModel
	}
	property var notifByNid: ({})

	function textosAcoes(n) {
		const acts = n.actions || [];
		const out = [];
		for (let i = 0; i < acts.length; i++)
			out.push(acts[i].text);
		return out;
	}

	function linhaNotif(n) {
		const acts = textosAcoes(n);
		return {
			nid: n.id,
			appName: n.appName,
			summary: n.summary,
			body: n.body,
			actionTextsJson: JSON.stringify(acts)
		};
	}

	function linhaToast(n) {
		return { appName: n.appName, summary: n.summary, body: n.body };
	}

	function reconstruirToasts() {
		// Notificacao expirada vira objeto morto: as propriedades ficam
		// undefined e sobra um card vazio na tela. Filtra antes de
		// montar o modelo.
		const vivas = [];
		for (const n of root.toasts) {
			try {
				if (n && n.summary !== undefined)
					vivas.push(n);
			} catch (e) {
			}
		}
		if (vivas.length !== root.toasts.length)
			root.toasts = vivas;
		toastModel.clear();
		for (const n of vivas)
			toastModel.append(linhaToast(n));
	}

	function invokeAction(nid, idx) {
		const n = root.notifByNid[nid];
		if (!n)
			return;
		const acts = n.actions || [];
		if (idx >= 0 && idx < acts.length)
			acts[idx].invoke();
	}

	Timer {
		id: toastTimer
		// 4,2s e o que o mako usava. Curto o bastante para nao
		// acumular, longo o bastante para ler o titulo.
		interval: 4200
		// repeat: com dois toasts, um unico disparo removia so o
		// primeiro e parava -- o segundo ficava vazio para sempre.
		repeat: true
		onTriggered: {
			if (root.toasts.length > 0) {
				root.toasts = root.toasts.slice(1);
				root.reconstruirToasts();
			}
			if (root.toasts.length === 0)
				toastTimer.stop();
		}
	}

	NotificationServer {
		id: notifServer
		actionsSupported: true
		bodyHyperlinksSupported: true
		inlineReplySupported: true

		onNotification: (n) => {
			// Mais nova primeiro, como o Notification Center do macOS.
			root.notificacoes = [n].concat(root.notificacoes);
			root.notifByNid[n.id] = n;
			if (root.notificacoes.length > root.notifLimite) {
				const fora = root.notificacoes.slice(root.notifLimite);
				root.notificacoes = root.notificacoes.slice(0, root.notifLimite);
				for (const f of fora)
					delete root.notifByNid[f.id];
			}
			// Insere no topo em vez de recriar o modelo: os delegates
			// que ja estao na tela continuam vivos.
			notifModel.insert(0, linhaNotif(n));
			while (notifModel.count > root.notifLimite)
				notifModel.remove(notifModel.count - 1);
			// DND: guarda na lista, mas nao anuncia.
			if (root.dnd)
				return;
			// Anuncia. No maximo dois: o terceiro empurra o
			// primeiro, que ja cumpriu os 4,2s dele.
			root.toasts = root.toasts.concat([n]).slice(-2);
			root.reconstruirToasts();
			cursorProc.running = false;
			cursorProc.running = true;
			toastTimer.restart();
		}
	}

	function openNotifications(x) {
		// Sem esta linha o painel ignora a posicao do cursor e abre onde a
		// janela ja estivesse. As outras acoes do popup fazem isto.
		root.popX = (x === undefined || x === -99999) ? -1 : x;
		root.mode = 5;
		// Nao some sozinho: o usuario abriu para LER.
		hideTimer.stop();
	}

	function fecharNotificacoes() {
		root.close();
	}

	function limparNotificacoes() {
		for (const n of root.notificacoes) {
			// Notificacao que ja expirou vira objeto invalido e
			// dismiss() lanca TypeError. Limpar o resto e o que
			// importa; a quebrada ja nao existe.
			try {
				n.dismiss();
			} catch (e) {
			}
		}
		root.notificacoes = [];
		root.notifByNid = ({});
		notifModel.clear();
		root.toasts = [];
		root.reconstruirToasts();
		toastTimer.stop();
	}

	// Recursos, do list-resources.sh
	// Altura do painel por modo. Fica em funcao porque ternario com seis
	// niveis fica ilegivel, e parentese faltando so aparece quando o popup
	// abre.
	function alturaPainel() {
		if (mode === 5) {
			// Altura REAL dos cartoes: com a linha de acoes o cartao tem
			// ~99px, e a estimativa fixa de 78 cortava os botoes no clip
			// do ListView. Teto de ~6 cartoes para o painel nao esticar
			// ate o fim da tela; o resto rola.
			const conteudo = notifList ? notifList.contentHeight : 0;
			return Math.max(120, 44 + Math.min(conteudo, 6 * 110) + 8);
		}
		if (mode === 3)
			return 300;
		if (mode === 4)
			return 322;
		if (mode === 1)
			return Math.max(64, 28 + sinks.length * 58
				+ (micInUse ? 56 : 0) + 32);
		if (mode === 2)
			// + linha do tema (26 do controle segmentado + 14 de espacamento).
			return (ddcAvailable ? 104 : 48) + 40;
		if (mode === 8)
			// cabecalho 24 + curva 190 + preamp 26 + presets 28
			// + 3 espacos de 8 + margens 2x14.
			return 24 + 190 + 26 + 28 + 3 * 8 + 28;
		if (mode === 6)
			return 96 + (bateria.perfis ? bateria.perfis.length : 3) * 52;
		// Bluetooth: cabecalho + chave + linha de busca + dispositivos.
		// Teto de 6 linhas visiveis, para o painel nao esticar ate a
		// altura da tela se a pessoa estiver perto de muita gente.
		if (mode === 7)
			return 136 + Math.min(btModel.count, 6) * 52;
		return 4;
	}

	// ------------------------------------------------------------------
	// Bateria / perfil de energia
	// ------------------------------------------------------------------
	// O objeto inteiro do battery.sh: carga, fonte, perfil, epp e a lista
	// de perfis. Tudo num so lugar porque o painel e pequeno e os dados
	// chegam juntos.
	property var bateria: ({})

	function readBattery() {
		readBatteryProc.running = false;
		readBatteryProc.running = true;
	}

	// Clique numa linha de perfil: aplica no TLP e re-le. A re-leitura
	// importa porque o TLP renomeia o perfil conforme a fonte (balanced
	// vira balanced/BAT, power-saver vira power-saver/SAV), entao o
	// check precisa vir do que ele gravou, nao do que pedimos.
	function applyPerfil(id) {
		applyPerfilProc.perfil = id;
		applyPerfilProc.running = false;
		applyPerfilProc.running = true;
	}

	// Faz o botao travar enquanto o TLP aplica: sao ~1 s de sudo e da para
	// clicar duas vezes, e o segundo comando brigaria com o primeiro.
	property bool aplicandoPerfil: false

	property var res: ({})
	property var temps: []
	ListModel {
		id: tempsModel
	}

	function syncTemps(arr) {
		const linhas = arr || [];
		let mesmo = tempsModel.count === linhas.length;
		if (mesmo) {
			for (let i = 0; i < linhas.length; i++) {
				if (tempsModel.get(i).entry.label !== linhas[i].label) {
					mesmo = false;
					break;
				}
			}
		}
		if (!mesmo) {
			tempsModel.clear();
			for (const t of linhas)
				tempsModel.append({ entry: t });
			return;
		}
		for (let i = 0; i < linhas.length; i++)
			tempsModel.setProperty(i, "entry", linhas[i]);
	}

	// Enquanto o painel de recursos esta aberto ele se atualiza sozinho;
	// fechado, nao ha polling -- ler recursos a cada segundo para nada
	// seria desperdicio de processo.
	property bool resTimerOn: false

	function applyResources(text) {
		try {
			const d = JSON.parse(text);
			root.res = d;
			root.temps = d.temp || [];
			syncResourceRows(d);
			syncTemps(root.temps);
		} catch (e) {
			// JSON quebrado nao pode apagar o painel que ja esta na tela.
			console.warn("list-resources.sh devolveu JSON invalido:", e);
		}
	}

	// Which linhas existem e quais sao os valores delas.
	function resourceRows(d) {
		if (!d || !d.cpu)
			return [];
		const c = d.cpu;
		const m = d.mem || {};
		const g = d.gpu || {};
		const linhas = [
			{ rotulo: "CPU", detalhe: c.cores + " nucleos",
				valor: c.percent, sufixo: "%" },
			{ rotulo: "Memoria", detalhe: m.usedMb + " MB de " + m.totalMb + " MB",
				valor: m.percent || 0, sufixo: "%" },
		];
		if (m.swapPercent !== undefined)
			linhas.push({ rotulo: "Swap",
				detalhe: m.swapUsedMb + " MB de " + m.swapTotalMb + " MB",
				valor: m.swapPercent, sufixo: "%" });

		// A barra da GPU mostra USO, como as demais. Temperatura tem
		// espaco proprio nos chips de sensor; aqui ela so acompanha como
		// detalhe, para nao sumir da linha.
		if (g.percent !== undefined) {
			linhas.push({ rotulo: g.name || "GPU",
				detalhe: g.celsius !== undefined ? g.celsius + " °C" : "",
				valor: g.percent, sufixo: "%" });
		}
		return linhas;
	}

	// Repopula so quando o CONJUNTO de linhas muda. No caso comum -- CPU,
	// memoria, swap e GPU sempre presentes -- so os valores sao escritos, e
	// os delegates vivem. E o que permite a barra animar em vez de nascer
	// do zero a cada leitura.
	function syncResourceRows(d) {
		const linhas = resourceRows(d);
		let mesmoEsqueleto = resModel.count === linhas.length;
		if (mesmoEsqueleto) {
			for (let i = 0; i < linhas.length; i++) {
				if (resModel.get(i).rotulo !== linhas[i].rotulo) {
					mesmoEsqueleto = false;
					break;
				}
			}
		}
		if (!mesmoEsqueleto) {
			resModel.clear();
			for (const l of linhas)
				resModel.append(l);
			return;
		}
		for (let i = 0; i < linhas.length; i++) {
			resModel.setProperty(i, "detalhe", linhas[i].detalhe);
			resModel.setProperty(i, "valor", linhas[i].valor);
			resModel.setProperty(i, "sufixo", linhas[i].sufixo);
		}
	}

	// As linhas do painel de recursos. Ver syncResourceRows: o modelo e um
	// ListModel, nao um array, porque o Repeater recria o delegate a cada
	// objeto novo e a barra nascia em zero.
	ListModel {
		id: resModel
	}

	function openResources(x) {
		// -99999 e a sentinela de "sem posicao" (open.sh manda isso so
		// quando o hyprctl falha). Usar x <= 0 aqui quebrava o monitor a
		// esquerda da origem: la o cursor tem x negativo de verdade.
		root.popX = (x === undefined || x === -99999) ? -1 : x;
		root.mode = 4;
		root.resTimerOn = true;
		// Nao dispara manual aqui: o resTimer tem triggeredOnStart e ja
		// faz a primeira leitura. Disparo duplo gerava overlap e JSON
		// truncado.
		hideTimer.restart();
	}

	Process {
		id: readResources
		command: ["/home/monteiro/.config/quickshell/popup/list-resources.sh"]
		running: false
		stdout: StdioCollector {
			onStreamFinished: root.applyResources(text)
		}
	}

	Timer {
		id: resTimer
		interval: 1000
		repeat: true
		running: root.resTimerOn
		triggeredOnStart: true
		onTriggered: {
			// Single-flight: se a leitura anterior ainda nao voltou
			// (maquina carregada), espera o proximo tick em vez de matar
			// no meio e parsear metade do JSON.
			if (readResources.running)
				return;
			readResources.running = true;
		}
	}

	// Monitor externo por DDC/CI. Vem do brightness-ddc.sh, que ja
	// escolhe o display certo (o primeiro "Display N" do detect, que
	// ignora o painel do laptop porque ele sai como "Invalid display").
	property bool ddcAvailable: false
	property string ddcDisplay: "1"
	property real ddcBrightness: 0
	property real ddcMax: 50

	// Enquanto o usuario arrasta, nao reescreve a cada pixel: guarda o
	// ultimo valor enviado e so chama o processo no onReleased.
	property bool dragging: false

	readonly property int maxVolume: 120

	// ------------------------------------------------------------------
	// Equalizador (helper eqctl.py, que fala com o EasyEffects)
	// ------------------------------------------------------------------
	readonly property string eqCtl: "/home/monteiro/.config/theming/eqctl.py"
	readonly property var eqFreqs: [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
	readonly property var eqLabels: ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

	property bool eqOnline: false
	property bool eqBypass: false
	property string eqPreset: ""
	property real eqPreamp: 0
	// Array novo a cada mudanca: o QML so notifica em atribuicao.
	property var eqGains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
	property var eqPresets: []
	// Enquanto ha arraste em andamento, o status vindo do helper nao
	// sobrescreve o valor local.
	property bool eqDragging: false

	// Fila de escrita: um unico Process, uma chamada por vez. Itens com a
	// mesma `key` (ex.: "b3", "pre") sao coalescidos -- so vale o ultimo.
	property var eqQueue: []
	property bool eqBusy: false
	property string eqTag: ""
	// Pendencias do debounce: { "b3": 2.5, "pre": -1 }
	property var eqPending: ({})

	function eqEnqueue(tag, key, args) {
		const q = root.eqQueue.slice();
		const item = { tag: tag, key: key, args: args };
		let i = key === "" ? -1 : q.findIndex(e => e.key === key);
		if (i >= 0)
			q[i] = item;
		else
			q.push(item);
		root.eqQueue = q;
		root.eqPump();
	}

	function eqPump() {
		if (root.eqBusy || root.eqQueue.length === 0)
			return;
		const q = root.eqQueue.slice();
		const it = q.shift();
		root.eqQueue = q;
		root.eqBusy = true;
		root.eqTag = it.tag;
		eqProc.command = [root.eqCtl].concat(it.args);
		eqProc.running = true;
	}

	function eqRefresh() {
		root.eqEnqueue("status", "status", ["status"]);
		root.eqEnqueue("presets", "presets", ["presets"]);
	}

	function eqParse(tag, text) {
		let j;
		try {
			j = JSON.parse(text.trim().split("\n").pop());
		} catch (e) {
			return;
		}
		if (j === null || typeof j !== "object")
			return;
		if (typeof j.online === "boolean")
			root.eqOnline = j.online;
		if (tag === "status") {
			if (root.eqDragging)
				return;
			if (typeof j.preset === "string")
				root.eqPreset = j.preset;
			if (typeof j.bypass === "boolean")
				root.eqBypass = j.bypass;
			if (typeof j.preamp === "number")
				root.eqPreamp = j.preamp;
			if (Array.isArray(j.bands) && j.bands.length === 10)
				root.eqGains = j.bands.map(b => Number(b.gain) || 0);
		} else if (tag === "presets") {
			if (Array.isArray(j.presets)) {
				// Generos na ordem do helper; "Flat" sempre por ultimo.
				const flat = j.presets.filter(n => String(n).toLowerCase() === "flat");
				root.eqPresets = j.presets.filter(n => String(n).toLowerCase() !== "flat")
					.concat(flat);
			}
			if (typeof j.current === "string" && j.current !== "")
				root.eqPreset = j.current;
		}
	}

	function eqFlush() {
		const p = root.eqPending;
		root.eqPending = ({});
		for (const k in p) {
			if (k === "pre")
				root.eqEnqueue("write", "pre", ["set-preamp", String(p[k])]);
			else
				root.eqEnqueue("write", k, ["set-band", k.substring(1), String(p[k])]);
		}
	}

	function eqSetBand(i, v, final) {
		const g = root.eqGains.slice();
		g[i] = v;
		root.eqGains = g;
		const p = root.eqPending;
		p["b" + i] = v;
		root.eqPending = p;
		hideTimer.restart();
		if (final) {
			eqDebounce.stop();
			root.eqFlush();
		} else if (!eqDebounce.running) {
			eqDebounce.start();
		}
	}

	function eqSetPreamp(v, final) {
		root.eqPreamp = v;
		const p = root.eqPending;
		p["pre"] = v;
		root.eqPending = p;
		hideTimer.restart();
		if (final) {
			eqDebounce.stop();
			root.eqFlush();
		} else if (!eqDebounce.running) {
			eqDebounce.start();
		}
	}

	function eqSetBypass(on) {
		root.eqBypass = on;
		hideTimer.restart();
		root.eqEnqueue("write", "bypass", ["bypass", on ? "on" : "off"]);
	}

	// Zera tudo na hora (curva e bandas achatam sem esperar o helper) e
	// descarta escritas pendentes de banda/preamp, que desfariam o reset.
	function eqReset() {
		eqDebounce.stop();
		root.eqPending = ({});
		root.eqQueue = root.eqQueue.filter(e => !/^(b\d|pre)$/.test(e.key));
		root.eqDragging = false;
		root.eqGains = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
		root.eqPreamp = 0;
		root.eqBypass = false;
		hideTimer.restart();
		root.eqEnqueue("write", "reset", ["reset"]);
		root.eqEnqueue("status", "status", ["status"]);
	}

	function eqLoadPreset(name) {
		root.eqPreset = name;
		hideTimer.restart();
		root.eqEnqueue("write", "", ["preset", name]);
		// As bandas mudam com o preset: relê o estado depois.
		root.eqEnqueue("status", "status", ["status"]);
	}

	Process {
		id: eqProc
		command: [root.eqCtl, "status"]
		stdout: StdioCollector {
			id: eqOut
			onStreamFinished: {
				root.eqParse(root.eqTag, eqOut.text);
				root.eqBusy = false;
				root.eqPump();
			}
		}
		// Reserva: se o processo morreu sem fechar o stdout, a fila nao
		// pode ficar presa.
		onExited: {
			if (root.eqBusy) {
				root.eqBusy = false;
				root.eqPump();
			}
		}
	}

	// Throttle de 40 ms durante o arraste (nao reinicia a cada pixel).
	Timer {
		id: eqDebounce
		interval: 40
		onTriggered: root.eqFlush()
	}

	// ------------------------------------------------------------------
	// IPC: o waybar chama por aqui
	// ------------------------------------------------------------------
	IpcHandler {
		target: "control"

		function showVolume(x: int): void {
			root.openVolume(x);
		}

		function showBrightness(x: int): void {
			root.openBrightness(x);
		}

		function showCalendar(x: int): void {
			root.openCalendar(x);
		}


		function showResources(x: int): void {
			root.openResources(x);
		}

		function showNotifications(x: int): void {
			root.openNotifications(x);
		}

		function showBluetooth(x: int): void {
			root.abrirBluetooth(x);
		}

		function showBattery(x: int): void {
			root.openBattery(x);
		}

		function showEqualizer(x: int): void {
			root.openEqualizer(x);
		}

		function hide(): void {
			root.close();
		}

		function clearNotifications(): void {
			root.limparNotificacoes();
		}
	}

	// ------------------------------------------------------------------
	// Acoes
	// ------------------------------------------------------------------
	function openVolume(x) {
		// -99999 e a sentinela de "sem posicao" (open.sh manda isso so
		// quando o hyprctl falha). Usar x <= 0 aqui quebrava o monitor a
		// esquerda da origem: la o cursor tem x negativo de verdade.
		root.popX = (x === undefined || x === -99999) ? -1 : x;
		root.refreshDevices();
		root.mode = 1;
		hideTimer.restart();
	}

	function openEqualizer(x) {
		root.popX = (x === undefined || x === -99999) ? -1 : x;
		root.eqRefresh();
		root.mode = 8;
		hideTimer.restart();
	}

	function openCalendar(x) {
		// -99999 e a sentinela de "sem posicao" (open.sh manda isso so
		// quando o hyprctl falha). Usar x <= 0 aqui quebrava o monitor a
		// esquerda da origem: la o cursor tem x negativo de verdade.
		root.popX = (x === undefined || x === -99999) ? -1 : x;
		root.mode = 3;
		// Ao abrir, volta para o mes de hoje: sair de novembro e voltar
		// amanha e encontrar a grade em branco e confuso.
		const agora = new Date();
		root.calYear = agora.getFullYear();
		root.calMonth = agora.getMonth();
		root.calTab = 0;
		hideTimer.restart();
	}

	function openBrightness(x) {
		// -99999 e a sentinela de "sem posicao" (open.sh manda isso so
		// quando o hyprctl falha). Usar x <= 0 aqui quebrava o monitor a
		// esquerda da origem: la o cursor tem x negativo de verdade.
		root.popX = (x === undefined || x === -99999) ? -1 : x;
		readBrightness.running = false;
		readBrightness.running = true;
		readDdc();
		root.mode = 2;
		hideTimer.restart();
	}

	// ------------------------------------------------------------------
	// Bluetooth
	// ------------------------------------------------------------------
	// Tudo por D-Bus, via Quickshell.Bluetooth: sem script para listar,
	// parear, conectar ou desconectar. O unico script e a busca, porque o
	// `discovering` do adaptador e somente leitura -- medir, gravar nele
	// devolve o valor antigo. Ver o comentario do bt-scan.sh.

	// O adaptador chega atras: o BlueZ so responde depois de inicializar, e
	// medido aqui ele ja veio depois de 1,2 s, em outras execucoes passou
	// de 4 s. Enquanto for nulo o painel mostra "ligando" em vez de lista
	// vazia, que pareceria falha.
	property bool btLigado: false
	property bool btPronto: false
	property bool btEscaneando: false
	property int btAguardando: 0
	property string btAviso: ""

	// As linhas do painel. Um ListModel, e nao o array do modulo, pelo
	// mesmo motivo dos recursos: o Repeater recria o delegate a cada
	// objeto novo, e conectar um aparelho piscaria a linha inteira.
	ListModel {
		id: btModel
	}

	// Estados do BluetoothDeviceState do quickshell. Confirmados na fonte
	// (src/bluetooth/device.hpp): 0 desconectado, 1 conectado,
	// 2 desconectando, 3 conectando.
	readonly property var _btEstados: ["desconectado", "conectado",
		"desconectando", "conectando"]

	function rotuloDispositivo(d) {
		// o `name` vem vazio em muita coisa nao pareada; o `deviceName`
		// tambem. Sem nome nenhum, o endereco e melhor que nada.
		return d.name || d.deviceName || d.address;
	}

	// Conectados primeiro, depois pareados, depois o resto; por nome dentro
	// de cada grupo. E a ordem em que a pessoa procura o aparelho dela.
	function linhasBt() {
		const ad = Bluetooth.defaultAdapter;
		if (!ad || !ad.enabled)
			return [];
		const lista = Bluetooth.devices.values.map(d => {
			return {
				addr: d.address,
				nome: rotuloDispositivo(d),
				estado: d.state,
				pareado: d.paired,
				bat: d.batteryAvailable ? Math.round(d.battery) : -1
			};
		});
		const peso = l => l.estado === 1 ? 0 : (l.pareado ? 1 : 2);
		lista.sort((a, b) => peso(a) - peso(b) || a.nome.localeCompare(b.nome));
		return lista;
	}

	// Repopula so quando o CONJUNTO muda. No caso comum so os estados
	// mudam, e os delegates ficam vivos -- e o que permite a linha
	// esmaecer em vez de piscar.
	function syncBt() {
		const ad = Bluetooth.defaultAdapter;
		root.btPronto = !!ad;
		if (!ad) {
			if (btModel.count > 0)
				btModel.clear();
			return;
		}
		root.btLigado = ad.enabled;
		root.btEscaneando = ad.discovering;

		const linhas = linhasBt();
		let mesmoEsqueleto = btModel.count === linhas.length;
		if (mesmoEsqueleto) {
			for (let i = 0; i < linhas.length; i++) {
				if (btModel.get(i).addr !== linhas[i].addr) {
					mesmoEsqueleto = false;
					break;
				}
			}
		}
		if (!mesmoEsqueleto) {
			btModel.clear();
			for (const l of linhas)
				btModel.append(l);
			return;
		}
		for (let i = 0; i < linhas.length; i++) {
			btModel.setProperty(i, "estado", linhas[i].estado);
			btModel.setProperty(i, "bat", linhas[i].bat);
		}
	}

	function alternarRadio() {
		const ad = Bluetooth.defaultAdapter;
		if (!ad)
			return;
		// Escrever `enabled` e o caminho real: e o que o rfkill e o
		// bluetoothctl usam. Ja testado -- true vira false e volta.
		ad.enabled = !ad.enabled;
		root.btAviso = "";
		// Duas leituras: a primeira pega o valor gravado, a segunda o
		// estado que o BlueZ realmente aplicou.
		syncBt();
		Qt.callLater(syncBt);
	}

	function acionarDispositivo(addr) {
		const ad = Bluetooth.defaultAdapter;
		if (!ad || !ad.enabled)
			return;
		const d = Bluetooth.devices.values.find(x => x.address === addr);
		if (!d)
			return;
		if (d.connected)
			d.disconnect();
		else
			d.connect();
		// Conectar leva segundos; a leitura na hora seguinte ainda mostra
		// o estado velho. O Timer do painel re-le ate chegar.
		syncBt();
	}

	function buscarDispositivos() {
		const ad = Bluetooth.defaultAdapter;
		if (!ad || !ad.enabled || root.btEscaneando)
			return;
		root.btAviso = "";
		root.btEscaneando = true;
		scanProc.running = false;
		scanProc.running = true;
	}

	function abrirBluetooth(x) {
		root.popX = (x === undefined || x === -99999) ? -1 : x;
		syncBt();
		root.mode = 7;
		// Nao some sozinho: parear leva tempo, e a pessoa precisa do
		// codigo de confirmacao na tela enquanto isso.
		hideTimer.stop();
		btTimer.running = true;
	}

	// Bateria e perfil de energia.
	//
	// Le antes de abrir, e nao depois: abrir com a coluna de perfis vazia e
	// so preencher depois faz o painel mudar de altura debaixo da mao da
	// pessoa. Lendo antes, ele ja abre do tamanho certo.
	function openBattery(x) {
		root.popX = (x === undefined || x === -99999) ? -1 : x;
		root.readBattery();
		root.mode = 6;
		// Fica aberto: trocar perfil e uma acao deliberada, e fechar
		// sozinho no meio do clique seria travar a mao da pessoa.
		hideTimer.stop();
	}

	function close() {
		root.mode = 0;
		root.dragging = false;
		root.eqDragging = false;
		eqDebounce.stop();
		root.eqFlush();
		root.resTimerOn = false;
		btTimer.running = false;
		root.popX = -1;
	}


	function parseDdc(text) {
		// "VCP 10 C 50 50" -- campos 4 (atual) e 5 (maximo).
		const f = text.trim().split(/\s+/);
		if (f.length >= 5) {
			const cur = parseInt(f[3]);
			const max = parseInt(f[4]);
			if (!isNaN(cur) && !isNaN(max) && max > 0) {
				root.ddcMax = max;
				root.ddcBrightness = Math.round((cur / max) * 100);
			}
		}
	}

	function readDdc() {
		readDdcProc.command = ["ddcutil", "--display", root.ddcDisplay,
			"--sleep-multiplier", "0.05", "getvcp", "10", "--terse"];
		readDdcProc.running = false;
		readDdcProc.running = true;
	}

	function parseBrightness(text) {
		// brightnessctl get devolve "65535" ou "65535 (42%)".
		// O texto tem "(N%)" que ja e a porcentagem; quando nao tem,
		// calcula a partir do maximo do device.
		const pct = /\(([0-9]+)%\)/.exec(text);
		if (pct) {
			root.brightness = parseInt(pct[1]);
			return;
		}
		const m = /([0-9]+)/.exec(text);
		if (m) {
			const raw = parseInt(m[1]);
			root.brightness = Math.round((raw / root.brightnessMax) * 100);
		}
	}

	property real brightnessMax: 65535


	// Troca de tema. A fonte da verdade e o script, que grava o estado,
	// ajusta o GTK e chama `ipc call theme apply`; Theme.mode so segue.
	Process {
		id: themeToggleProc
		property string alvo: "light"
		command: ["/home/monteiro/.config/theming/theme-toggle.sh", alvo]
	}

	Process {
		id: readBrightness
		command: ["brightnessctl", "get"]
		stdout: StdioCollector {
			id: brightOut
			onStreamFinished: root.parseBrightness(brightOut.text)
		}
	}



	Process {
		id: readDdcProc
		stdout: StdioCollector {
			id: ddcOut
			onStreamFinished: {
				root.ddcAvailable = ddcOut.text.indexOf("VCP") !== -1;
				if (root.ddcAvailable) root.parseDdc(ddcOut.text);
			}
		}
	}

	// sysfs (painel do notebook): instantaneo, aceita qualquer passo.
	Process {
		id: writeBrightness
		function apply(v) {
			const pct = Math.round(Math.min(100, Math.max(1, v)));
			root.brightness = pct;
			writeBrightness.command = ["brightnessctl", "set", pct + "%"];
			writeBrightness.running = false;
			writeBrightness.running = true;
		}
		onExited: {
			readBrightness.running = false;
			readBrightness.running = true;
		}
	}

	// DDC/CI (monitor externo): ~230ms por setvcp e o barramento I2C
	// aguenta ~4 ops/s. Por isso o arrasto so escreve ao soltar, nunca a
	// cada pixel -- que e o que onPressedChanged ja faz.
	Process {
		id: writeDdc
		function apply(v) {
			const raw = Math.round((v / 100) * root.ddcMax);
			root.ddcBrightness = Math.round(v);
			writeDdc.command = ["ddcutil", "--display", root.ddcDisplay,
				"--sleep-multiplier", "0.05", "setvcp", "10", String(raw)];
			writeDdc.running = false;
			writeDdc.running = true;
		}
		onExited: root.readDdc();
	}

	Process {
		id: openPavu
		function apply() {
			openPavu.command = ["pavucontrol"];
			openPavu.startDetached();
			root.close();
		}
	}

	// Esconde sozinho quando ninguem mexe
	Timer {
		id: hideTimer
		interval: 5000
		// O equalizador (modo 8) fica aberto enquanto se ajusta de ouvido;
		// so fecha por clique fora. Os outros modos seguem como antes.
		onTriggered: {
			if (root.mode !== 8)
				root.close();
		}
	}

	// ------------------------------------------------------------------
	// A janela
	// ------------------------------------------------------------------
	PanelWindow {
		id: panel

		// A janela precisa IR para a tela onde foi clicado. Sem isso ela
		// fica presa no monitor do notebook, e o localX -- que é a
		// posição do cursor dentro da tela certa -- era aplicado na tela
		// errada, resultado no meio.
		screen: root.telaAtual

		visible: root.mode !== 0
		// Ignore = nao reserva espaco na area exclusiva; e um popup, nao uma barra.
		exclusionMode: ExclusionMode.Ignore

		// Anchors do PanelWindow so tem left/right/top/bottom
		// (src/window/panelinterface.hpp, classe Anchors): nao existe
		// centralizar horizontal por aqui. A janela estica de ponta a ponta e
		// a caixa dentro dela que se centraliza.
		anchors {
			top: true
			left: true
			right: true
		}

		// "topMargin" nao existe: a propriedade e "margins", com um grupo.
		// 34 - 32 de folga da sombra: a caixa visivel continua a 34px do
		// topo, e os 32px acima dela existem so para a sombra respirar.
		margins {
			top: 0
		}

		color: "transparent"
		implicitHeight: boxShadow.height + 2

		// Clique fora da caixa fecha. Cobre a janela toda, que e full-width.
		MouseArea {
			anchors.fill: parent
			acceptedButtons: Qt.LeftButton
			onClicked: root.close()
		}

		// A caixa. E FILHA do painel, e os layouts sao filhos da caixa --
		// antes eles eram irmaos e ocupavam os 1920px da janela, com o
		// conteudo caindo fora dos 300px da caixa.
		// A caixa vive dentro de um item com folga (sombra): o
		// RectangularShadow desenha atras dela e precisa de espaco na
		// janela para o blur nao ser cortado.
		Item {
			id: boxShadow
			// Folga em volta da caixa para a sombra: a janela tem a
			// altura exata da caixa, e um blur que ultrapasse o item
			// seria cortado reto -- era o "feixe" que aparecia.
			readonly property int sombra: 34
			readonly property int boxWidth: root.mode === 8 ? 520 : 340
			width: boxWidth + sombra * 2
			height: root.alturaPainel() + sombra * 2
			// Segue o cursor quando o popup foi aberto por clique; com popX
			// negativo cai no centro, que e o caso de quem abre por tecla.
			//
			// Sem usar anchors de proposito: ancorar e posicionar sao
			// mecanismos que se brigam -- com "horizontalCenter: undefined"
			// a ancora continuava ditando o x e o popup ia para a borda
			// esquerda. Aqui o x e calculado direto.
			// O +sombra desconta a folga para a CAIXA ficar centrada no
			// cursor, e nao o item com a sombra.
			x: root.popX === -1
				? (parent.width - width) / 2
				: Math.max(0, Math.min(parent.width - width,
					root.localX - sombra - boxWidth / 2))

			// Sombra de retangulo arredondado: segue o radius da caixa e
			// desenha FORA do item (com folga na janela), ao contrario do
			// DropShadow antigo, que era recortado no proprio tamanho.
			RectangularShadow {
				anchors.fill: box
				radius: box.radius
				blur: 26
				offset: Qt.vector2d(0, 8)
				color: Theme.scrim
			}

			Rectangle {
				id: box
				x: boxShadow.sombra
				y: boxShadow.sombra
				width: boxShadow.boxWidth
				height: root.alturaPainel()
				radius: 14
			// Tokens do macOS modo escuro. Antes era a paleta Catppuccin,
			// que nao e a do macOS. Nao escrever os codigos antigos aqui:
			// o teste varre o arquivo procurando eles e se auto-alerta.
			color: Theme.background
			border.width: 1
			border.color: Theme.border

			// Clique dentro da caixa nao pode cair no MouseArea de
			// "clique fora" (que fecha o painel). Fica atras dos layouts
			// e so recebe as areas vazias.
			MouseArea {
				anchors.fill: parent
				acceptedButtons: Qt.AllButtons
			}

			// ---------------- volume ----------------
			// ---------------- volume ----------------
			// Lista de aparelhos, no padrao do Control Center do macOS: cada
			// sink e uma linha com nome e slider proprios, e clicar no nome
			// torna ele o default. Antes era um slider unico do @DEFAULT_,
			// que escondia os outros aparelhos atras do pavucontrol.
			ColumnLayout {
				id: volCol
				visible: root.mode === 1
				anchors.fill: parent
				anchors.margins: 14
				spacing: 4

				Repeater {
					model: sinksModel

					delegate: Rectangle {
						required property var entry
						Layout.fillWidth: true
						Layout.preferredHeight: 58
						radius: 10
						// Card um nivel acima da superficie, como os tiles do
						// Control Center. Borda azul marca o default.
						// Hover do nome/% clareia um tom o card: avisa que a
						// linha e clicavel sem inventar cor de destaque nova.
						color: (nameArea.containsMouse || pctArea.containsMouse) ? Theme.surfaceHover : Theme.surface
						border.width: 1
						border.color: entry.default ? Theme.accent : Theme.border
						// Enquanto o botao esta apertado, o numero mostra o valor
						// sob o dedo. Sem isto so atualizava no onCommitted, e
						// arrastar parecia nao mudar nada.
						readonly property real shown: sinkSlider.pressed ? sinkSlider.value : entry.volume
						readonly property bool shownMuted: sinkSlider.pressed ? false : entry.muted

						// Escrita durante o arraste, com limite de taxa. Sem o
						// limite, cada pixel do arraste abriria um processo
						// pactl. ~20 por segundo e imperceptivel e nao
						// entope o pipewire.
						property real lastSent: 0
						property int minIntervalMs: 50

						function sendLive(v) {
							const agora = Date.now();
							if (agora - lastSent < minIntervalMs)
								return;
							lastSent = agora;
							writeDevice.setVolume(entry.id, v);
						}

						ColumnLayout {
							anchors.fill: parent
							anchors.margins: 10
							spacing: 6

							RowLayout {
								Layout.fillWidth: true
								spacing: 8

								Text {
									text: shownMuted ? "\uf026" : "\uf028"
									color: shownMuted ? Theme.danger : Theme.textSecondary
									font.pixelSize: 13
									font.family: "JetBrainsMono Nerd Font"

									MouseArea {
										anchors.fill: parent
										cursorShape: Qt.PointingHandCursor
										onClicked: writeDevice.setMute(entry.id)
									}
								}

								Text {
									Layout.fillWidth: true
									text: entry.label
									color: Theme.text
									font.pixelSize: 13
									font.family: "JetBrainsMono Nerd Font"
									font.weight: entry.default ? Font.DemiBold : Font.Normal
									elide: Text.ElideRight

									// Os MouseAreas ficam dentro do nome e do % (e nao na
									// linha toda) para nao cobrir o icone de mudo, que tem
									// o proprio clique, nem invadir o slider logo abaixo.
									MouseArea {
										id: nameArea
										anchors.fill: parent
										hoverEnabled: true
										cursorShape: Qt.PointingHandCursor
										onClicked: {
											writeDevice.setDefault(entry.id);
											hideTimer.restart();
										}
									}
								}

								Text {
									text: shownMuted ? "mudo" : Math.round(shown) + "%"
									color: shownMuted ? Theme.danger : Theme.textSecondary
									font.pixelSize: 12
									font.family: "JetBrainsMono Nerd Font"

									MouseArea {
										id: pctArea
										anchors.fill: parent
										hoverEnabled: true
										cursorShape: Qt.PointingHandCursor
										onClicked: {
											writeDevice.setDefault(entry.id);
											hideTimer.restart();
										}
									}
								}
							}

							MacSlider {
								id: sinkSlider
								Layout.fillWidth: true
								from: 0
								to: root.maxVolume
								value: entry.volume

								onPressedChanged: {
									hideTimer.restart();
									root.dragging = pressed;
								}
								onDragged: function (v) {
									sendLive(v);
								}
								onCommitted: function (v) {
									// Ultimo valor, sem passar pelo limite de taxa: se
									// caiu fora da janela, ele nunca foi enviado.
									lastSent = 0;
									writeDevice.setVolume(entry.id, v);
								}
							}
						}
					}
				}

				// Divisor antes do microfone.
				Rectangle {
					Layout.fillWidth: true
					Layout.preferredHeight: 1
					Layout.topMargin: 6
					Layout.bottomMargin: 6
					visible: root.micInUse
					color: Theme.divider
				}

				// Microfone: so aparece em uso, como o indicador laranja do
				// macOS. Em repouso a linha some em vez de ocupar espaco.
				Repeater {
					// Um por source era ruido: a maquina tem ALC256 Analog e Fuxi-H3, e o que
					// interessa e o microfone em uso. Modelo estavel via
					// micModel (syncDevices), e nao array inline novo a
					// cada avaliacao -- mesmo motivo do sinksModel.
					model: micModel

					delegate: Rectangle {
						required property var entry
						Layout.fillWidth: true
						Layout.preferredHeight: 44
						radius: 10
						color: Theme.surface
						border.width: 1
						border.color: Theme.border

						RowLayout {
							anchors.fill: parent
							anchors.margins: 10
							spacing: 8

							Text {
								Layout.preferredWidth: 18
								text: "\uf130"
								color: Theme.warning
								font.pixelSize: 13
								font.family: "JetBrainsMono Nerd Font"
							}

							Text {
								Layout.fillWidth: true
								text: entry.label
								color: Theme.text
								font.pixelSize: 13
								font.family: "JetBrainsMono Nerd Font"
								elide: Text.ElideRight
							}

							Text {
								text: entry.volume + "%"
								color: Theme.textSecondary
								font.pixelSize: 12
								font.family: "JetBrainsMono Nerd Font"
							}

							Text {
								text: entry.muted ? "\uf026" : "\uf130"
								color: entry.muted ? Theme.danger : Theme.textSecondary
							font.pixelSize: 13
							font.family: "JetBrainsMono Nerd Font"

							MouseArea {
									anchors.fill: parent
									cursorShape: Qt.PointingHandCursor
									onClicked: writeDevice.setMute(entry.id)
								}
							}
						}
					}
				}

				// ---------------- mais ajustes ----------------
				// Dentro do ColumnLayout do volume, e nao como irmo: o volCol
				// tem anchors.fill, entao um Rectangle irmao ficaria por cima
				// da lista.
				RowLayout {
					Layout.alignment: Qt.AlignHCenter
					Layout.topMargin: 6
					spacing: 6

					Rectangle {
						id: moreBtn
						implicitWidth: moreLabel.implicitWidth + 24
						implicitHeight: 26
						radius: 6
						color: "transparent"

						Text {
							id: moreLabel
							anchors.centerIn: parent
							text: "mais ajustes"
							color: Theme.textSecondary
							font.pixelSize: 12
							font.family: "JetBrainsMono Nerd Font"
						}

						MouseArea {
							anchors.fill: parent
							hoverEnabled: true
							cursorShape: Qt.PointingHandCursor
							onEntered: moreBtn.color = Theme.surface
							onExited: moreBtn.color = "transparent"
							onPressed: hideTimer.restart()
							onClicked: openPavu.apply()
						}
					}

					// Equalizador: abre o modo 8 na mesma posicao.
					Rectangle {
						id: eqBtn
						implicitWidth: 30
						implicitHeight: 26
						radius: 6
						color: "transparent"

						Text {
							anchors.centerIn: parent
							text: ""
							color: Theme.textSecondary
							font.pixelSize: 16
							font.family: "JetBrainsMono Nerd Font"
						}

						MouseArea {
							anchors.fill: parent
							hoverEnabled: true
							cursorShape: Qt.PointingHandCursor
							onEntered: eqBtn.color = Theme.surface
							onExited: eqBtn.color = "transparent"
							onPressed: hideTimer.restart()
							onClicked: root.openEqualizer(root.popX === -1 ? -99999 : root.popX)
						}
					}
				}
			}

			// ---------------- notificacoes ----------------
			// Lista no spirit do Notification Center do macOS: cabecalho
			// com o total e um botao de limpar, e um cartao por
			// notificacao com as acoes quando o app as oferece.
			ColumnLayout {
				id: notifCol
				visible: root.mode === 5
				anchors.fill: parent
				anchors.margins: 12
				spacing: 8

				RowLayout {
					Layout.fillWidth: true

					Text {
						Layout.fillWidth: true
						text: root.notificacoes.length === 0
							? "notificacoes"
							: "notificacoes (" + root.notificacoes.length + ")"
						color: Theme.text
						font.pixelSize: 13
						font.weight: Font.DemiBold
						font.family: "JetBrainsMono Nerd Font"
					}

					// Botoes com padding: antes o MouseArea cobria so os
					// glifos e um clique de 1px fora fechava o painel.
					Item {
						id: limparBtn
						Layout.preferredWidth: limparLabel.implicitWidth + 14
						Layout.preferredHeight: 20
						visible: root.notificacoes.length > 0

						Rectangle {
							anchors.fill: parent
							radius: 4
							color: limparMa.containsMouse
								? Theme.overlaySoft : "transparent"
						}

						Text {
							id: limparLabel
							anchors.centerIn: parent
							text: "limpar"
							color: Theme.textSecondary
							font.pixelSize: 11
							font.family: "JetBrainsMono Nerd Font"
						}

						MouseArea {
							id: limparMa
							anchors.fill: parent
							hoverEnabled: true
							cursorShape: Qt.PointingHandCursor
							onClicked: root.limparNotificacoes()
						}
					}

					Item {
						id: fecharBtn
						Layout.preferredWidth: fecharLabel.implicitWidth + 14
						Layout.preferredHeight: 20

						Rectangle {
							anchors.fill: parent
							radius: 4
							color: fecharMa.containsMouse
								? Theme.overlaySoft : "transparent"
						}

						Text {
							id: fecharLabel
							anchors.centerIn: parent
							text: "x"
							color: Theme.textSecondary
							font.pixelSize: 13
							font.family: "JetBrainsMono Nerd Font"
						}

						MouseArea {
							id: fecharMa
							anchors.fill: parent
							hoverEnabled: true
							cursorShape: Qt.PointingHandCursor
							onClicked: root.fecharNotificacoes()
						}
					}
				}

				// Vazio: um placeholder curto e honesto, em vez de um
				// painel em branco sem explicacao.
				Text {
					Layout.fillWidth: true
					visible: root.notificacoes.length === 0
					text: "nenhuma notificacao"
					color: Theme.textMuted
					font.pixelSize: 12
					font.family: "JetBrainsMono Nerd Font"
					horizontalAlignment: Text.AlignHCenter
					Layout.topMargin: 20
					Layout.bottomMargin: 20
				}

				ListView {
					id: notifList
					Layout.fillWidth: true
					Layout.fillHeight: true
					clip: true
					spacing: 6
					model: notifModel
					// Sem ScrollBar visivel: no macOS a lista rola sem barra
					// e o cursor de scroll ja da o feedback.

					delegate: Rectangle {
						id: cartaoNotif
						required property var nid
						required property string appName
						required property string summary
						required property string body
						required property string actionTextsJson
						// ListModel nao devolve array JS (vira um objeto
						// com count), entao a lista viaja como JSON e e
						// convertida aqui.
						readonly property var actionList: {
							try {
								return JSON.parse(actionTextsJson || "[]");
							} catch (e) {
								return [];
							}
						}
						required property int index
						width: ListView.view.width
						height: cartao.implicitHeight + 16
						radius: 10
						color: Theme.surface

						ColumnLayout {
							id: cartao
							// So topo e lados: com anchors.fill a altura do
							// delegate (cartao.implicitHeight + 16) virava
							// loop de binding e o fim do cartao era cortado
							// -- a linha de acoes aparecia pela metade.
							anchors.left: parent.left
							anchors.right: parent.right
							anchors.top: parent.top
							anchors.margins: 8
							spacing: 4

							Text {
								Layout.fillWidth: true
								text: cartaoNotif.appName
								color: Theme.textMuted
								font.pixelSize: 10
								font.family: "JetBrainsMono Nerd Font"
								elide: Text.ElideRight
							}

							Text {
								Layout.fillWidth: true
								text: cartaoNotif.summary
								color: Theme.text
								font.pixelSize: 13
								font.weight: Font.DemiBold
								font.family: "JetBrainsMono Nerd Font"
								wrapMode: Text.WordWrap
								maximumLineCount: 2
								elide: Text.ElideRight
							}

							Text {
								Layout.fillWidth: true
								visible: cartaoNotif.body !== ""
								text: cartaoNotif.body
								color: Theme.textSecondary
								font.pixelSize: 11
								font.family: "JetBrainsMono Nerd Font"
								wrapMode: Text.WordWrap
								maximumLineCount: 3
								elide: Text.ElideRight
							}

							// Acoes do app ("Mostrar", "Responder"...). Sem
							// isso a notificacao e so leitura. O modelo e a
							// lista de TEXTOS (dado puro); o invoke() vai
							// pelo mapa notifByNid, que tem o objeto vivo.
							RowLayout {
								id: acoesRow
								Layout.fillWidth: true
								visible: cartaoNotif.actionList.length > 0
								spacing: 6
								Layout.topMargin: 2

								Repeater {
									model: cartaoNotif.actionList

									delegate: Rectangle {
										id: acao
										required property string modelData
										required property int index
										implicitWidth: acaoLabel.implicitWidth + 16
										implicitHeight: 22
										radius: 6
										color: Theme.surfaceHover

										Text {
											id: acaoLabel
											anchors.centerIn: parent
											text: acao.modelData
											color: Theme.text
											font.pixelSize: 11
											font.family: "JetBrainsMono Nerd Font"
										}

										MouseArea {
											anchors.fill: parent
											cursorShape: Qt.PointingHandCursor
											onClicked: root.invokeAction(
												cartaoNotif.nid, acao.index)
										}
									}
								}
							}
						}
					}
				}
			}

			// ---------------- calendario ----------------
			// Cabecalho com navegacao, dias da semana, grade. Tokens do
			// macOS: hoje e um circulo azul cheios, o resto e texto.
			ColumnLayout {
				id: calCol
				visible: root.mode === 3
				anchors.fill: parent
				anchors.margins: 14
				spacing: 8

				// Abas: o relogio e o hub de calendario + notificacoes,
				// como o Notification Center do macOS.
				RowLayout {
					Layout.fillWidth: true
					spacing: 6

					Repeater {
						model: [["Calendario", 0], ["Notificacoes", 1]]

						delegate: Rectangle {
							required property var modelData
							Layout.fillWidth: true
							implicitHeight: 24
							radius: 12
							color: root.calTab === modelData[1]
								? Theme.accent : Theme.overlaySoft

							Text {
								anchors.centerIn: parent
								text: modelData[0]
								color: root.calTab === modelData[1]
									? Theme.accentText : Theme.text
								font.pixelSize: 11
								font.family: "JetBrainsMono Nerd Font"
							}

							MouseArea {
								anchors.fill: parent
								cursorShape: Qt.PointingHandCursor
								onClicked: {
									root.calTab = modelData[1];
									hideTimer.restart();
								}
							}
						}
					}
				}

				RowLayout {
					id: calNav
					visible: root.calTab === 0
					Layout.fillWidth: true

					Text {
						Layout.fillWidth: true
						// Mes por extenso: "outubro de 2026".
						text: root.meses[root.calMonth] + " de " + root.calYear
						color: Theme.text
						font.pixelSize: 14
						font.family: "JetBrainsMono Nerd Font"
					}

					Text {
						text: "\u2039"
						color: Theme.textSecondary
						font.pixelSize: 17
						font.family: "JetBrainsMono Nerd Font"
						MouseArea {
							anchors.fill: parent
							cursorShape: Qt.PointingHandCursor
							onClicked: root.calMonth--
							onPressed: hideTimer.restart()
						}
					}

					Text {
						text: "\u203a"
						color: Theme.textSecondary
						font.pixelSize: 17
						font.family: "JetBrainsMono Nerd Font"
						MouseArea {
							anchors.fill: parent
							cursorShape: Qt.PointingHandCursor
							onClicked: root.calMonth++
							onPressed: hideTimer.restart()
						}
					}
				}

				// Cabecalho dos dias da semana. A grade comeca na segunda.
				RowLayout {
					visible: root.calTab === 0
					Layout.fillWidth: true
					Repeater {
						model: ["seg", "ter", "qua", "qui", "sex", "sab", "dom"]
						delegate: Text {
							required property string modelData
							Layout.fillWidth: true
							horizontalAlignment: Text.AlignHCenter
							text: modelData
							color: Theme.textMuted
							font.pixelSize: 10
							font.family: "JetBrainsMono Nerd Font"
						}
					}
				}

				GridLayout {
					visible: root.calTab === 0
					columns: 7
					columnSpacing: 0
					rowSpacing: 2
					Layout.fillWidth: true

					Repeater {
					model: root.calCells
					delegate: Item {
						id: calCell
						required property var modelData
						// Num Repeater com required property, o index tambem
						// precisa ser declarado -- sem isso o QML loga
						// "index is not defined" e o fimDeSemana fica
						// indefinido.
						required property int index
						Layout.fillWidth: true
						Layout.preferredHeight: 30

						readonly property var hoje: root.calToday()
						readonly property bool isHoje: modelData !== null
							&& modelData === hoje[0]
							&& root.calMonth === hoje[1]
							&& root.calYear === hoje[2]
						readonly property bool fimDeSemana: (index % 7) >= 5

						Text {
							anchors.centerIn: parent
							width: 26
							height: 26
							horizontalAlignment: Text.AlignHCenter
							verticalAlignment: Text.AlignVCenter
							text: calCell.modelData === null ? "" : calCell.modelData
							// Hoje: circulo azul cheio. No macOS o dia de
							// hoje e o unico elemento com cor de destaque.
							color: calCell.isHoje ? Theme.accentText : (calCell.fimDeSemana ? Theme.textSecondary : Theme.text)
							font.pixelSize: 12
							font.family: "JetBrainsMono Nerd Font"
							font.weight: calCell.isHoje ? Font.DemiBold : Font.Normal

							Rectangle {
								anchors.centerIn: parent
								width: 26
								height: 26
								radius: 13
								visible: calCell.isHoje
								// z:-1 desenha o circulo ATRAS do numero. Como
								// filho do Text, sem isto ele pintava por cima
								// e escondia o dia.
								z: -1
								color: Theme.accent
							}
						}
					}
					}
				}

				Text {
					visible: root.calTab === 1 && notifModel.count === 0
					Layout.fillWidth: true
					Layout.fillHeight: true
					horizontalAlignment: Text.AlignHCenter
					verticalAlignment: Text.AlignVCenter
					text: "Sem notificacoes"
					color: Theme.textMuted
					font.pixelSize: 12
					font.family: "JetBrainsMono Nerd Font"
				}

				ListView {
					id: hubNotif
					visible: root.calTab === 1
					Layout.fillWidth: true
					Layout.fillHeight: true
					clip: true
					spacing: 6
					model: notifModel

					delegate: Rectangle {
						id: hubRow
						required property string appName
						required property string summary
						width: ListView.view.width
						height: 46
						radius: 8
						color: Theme.surface

						Column {
							anchors.fill: parent
							anchors.margins: 8
							spacing: 2

							Text {
								text: hubRow.appName
								color: Theme.textMuted
								font.pixelSize: 9
								font.family: "JetBrainsMono Nerd Font"
							}

							Text {
								width: parent.width
								text: hubRow.summary
								color: Theme.text
								font.pixelSize: 12
								elide: Text.ElideRight
								font.family: "JetBrainsMono Nerd Font"
							}
						}
					}
				}
			}

			// ---------------- recursos ----------------
			// No spirit do Activity Monitor: rotulo, valor e barra por
			// recurso, com a cor mudando por faixa. So faz polling enquanto
			// o painel esta aberto.
			ColumnLayout {
				id: resCol
				visible: root.mode === 4
				anchors.fill: parent
				anchors.margins: 14
				spacing: 10

				Repeater {
				// ListModel e nao um array no model: o Repeater recria o
					// delegate sempre que o model e um objeto novo, e um
					// delegate recriado nasce com a barra em zero -- era o
					// "zera e carrega" que aparecia a cada segundo. Com
					// ListModel so as linhas que entram ou saem mexem no
					// delegate; os valores sao atualizados no lugar, a barra
					// mantem o estado e pode animar.
					model: resModel

					delegate: Item {
						required property string rotulo
						required property string detalhe
						required property real valor
						required property string sufixo
						Layout.fillWidth: true
						Layout.preferredHeight: 44

						ColumnLayout {
							anchors.fill: parent
							spacing: 5

							RowLayout {
								Layout.fillWidth: true

								Text {
									Layout.fillWidth: true
									text: rotulo
									color: Theme.text
									font.pixelSize: 13
									font.weight: Font.DemiBold
									font.family: "JetBrainsMono Nerd Font"
								}

								Text {
									text: detalhe
									color: Theme.textMuted
									font.pixelSize: 11
									font.family: "JetBrainsMono Nerd Font"
								}

								Text {
									// O numero tambem anima, junto com a barra: mudar
									// os dois no mesmo tempo le o olho como uma
									// transicao so.
									text: Math.round(valor) + sufixo
									color: Theme.textSecondary
									font.pixelSize: 12
									font.family: "JetBrainsMono Nerd Font"
								}
							}

							StatBar {
								Layout.fillWidth: true
								Layout.preferredHeight: 8
								percent: valor
							}
						}
					}
				}

				// Divisor antes dos sensores.
				Rectangle {
					Layout.fillWidth: true
					Layout.preferredHeight: 1
					color: Theme.divider
				}

				Text {
					Layout.fillWidth: true
					// Chips de sensor. A barra da GPU agora mostra uso (%),
					// entao a temperatura dela aparece aqui como as demais.
					text: "temperaturas"
					color: Theme.textMuted
					font.pixelSize: 10
					font.family: "JetBrainsMono Nerd Font"
				}

				Flow {
					Layout.fillWidth: true
					spacing: 6

					Repeater {
						model: tempsModel

						delegate: Rectangle {
							required property var entry
							implicitWidth: tempText.implicitWidth + 14
							implicitHeight: 22
							radius: 6
							color: Theme.surface

							Text {
								id: tempText
								anchors.centerIn: parent
								// Acima de 80 o texto fica vermelho: e o ponto em
								// que o CPU comeca a reduzir frequencia.
								text: entry.label + " " + Math.round(entry.celsius) + "°"
								color: entry.celsius >= 80 ? Theme.danger : Theme.textSecondary
								font.pixelSize: 11
								font.family: "JetBrainsMono Nerd Font"

								// Transiciona junto com a barra: cruzar os 80 C
								// vira uma troca de cor, e nao um piscar.
								Behavior on color {
									ColorAnimation {
										duration: 380
									}
								}
							}
						}
					}
				}
			}

			// ---------------- brilho ----------------
			// Uma barra por alvo, cada uma rotulada. O painel do notebook e
			// sysfs (amdgpu_bl1, instantaneo); o de casa e DDC/CI, que aceita
			// ~4 ops/s. Devices diferentes, ritmos diferentes.
			ColumnLayout {
				id: brightCol
				visible: root.mode === 2
				anchors.fill: parent
				anchors.margins: 16
				spacing: 14

				RowLayout {
					spacing: 10
					Layout.fillWidth: true

					Text {
						Layout.preferredWidth: 20
						text: "\uf0e0"
						color: Theme.text
						font.pixelSize: 15
						font.family: "JetBrainsMono Nerd Font"
					}

					Text {
						text: "notebook"
						color: Theme.textLabel
						font.pixelSize: 10
						font.family: "JetBrainsMono Nerd Font"
					}

					MacSlider {
						id: brightSlider
						Layout.fillWidth: true
						from: 0
						to: 100
						value: root.brightness

						onPressedChanged: {
							hideTimer.restart();
							root.dragging = pressed;
						}
						onCommitted: function (v) {
							writeBrightness.apply(v);
						}
					}

					Text {
						Layout.preferredWidth: 36
						text: Math.round(root.brightness) + "%"
						color: Theme.textSecondary
						font.pixelSize: 12
						font.family: "JetBrainsMono Nerd Font"
						horizontalAlignment: Text.AlignRight
					}
				}

				// A barra do monitor externo so aparece se o DDC responder.
				// Desligado, ela some em vez de mostrar 0%, que seria mentira.
				RowLayout {
					spacing: 10
					Layout.fillWidth: true
					visible: root.ddcAvailable

					Text {
						Layout.preferredWidth: 20
						text: "\uf0e2"
						color: Theme.text
						font.pixelSize: 15
						font.family: "JetBrainsMono Nerd Font"
					}

					Text {
						text: "externo"
						color: Theme.textLabel
						font.pixelSize: 10
						font.family: "JetBrainsMono Nerd Font"
					}

					MacSlider {
						id: ddcSlider
						Layout.fillWidth: true
						from: 0
						to: 100
						value: root.ddcBrightness

						onPressedChanged: {
							hideTimer.restart();
							root.dragging = pressed;
						}
						onCommitted: function (v) {
							writeDdc.apply(v);
						}
					}

					Text {
						Layout.preferredWidth: 36
						text: Math.round(root.ddcBrightness) + "%"
						color: Theme.textSecondary
						font.pixelSize: 12
						font.family: "JetBrainsMono Nerd Font"
						horizontalAlignment: Text.AlignRight
					}
				}

				// Tema do sistema. A chave so mostra Theme.mode; o clique
				// pede ao script, e o `theme apply` por IPC confirma.
				RowLayout {
					spacing: 10
					Layout.fillWidth: true

					Text {
						Layout.preferredWidth: 20
						text: ""
						color: Theme.text
						font.pixelSize: 15
						font.family: "JetBrainsMono Nerd Font"
					}

					Text {
						text: "tema"
						color: Theme.textSecondary
						font.pixelSize: 12
						font.family: "JetBrainsMono Nerd Font"
					}

					Item {
						Layout.fillWidth: true
					}

					// Controle segmentado: dois botoes explicitos.
					Rectangle {
						id: temaSeg
						Layout.preferredWidth: 150
						Layout.preferredHeight: 26
						radius: height / 2
						color: Theme.surfaceHover
						border.width: 1
						border.color: Theme.border

						Repeater {
							model: [
								{ rotulo: "escuro", modo: "dark" },
								{ rotulo: "claro", modo: "light" }
							]

							delegate: Rectangle {
								id: seg
								required property var modelData
								required property int index
								readonly property bool ativo: Theme.mode === modelData.modo

								x: 2 + index * (temaSeg.width - 4) / 2
								y: 2
								width: (temaSeg.width - 4) / 2
								height: temaSeg.height - 4
								radius: height / 2
								color: ativo ? Theme.accent
									: segMouse.pressed ? Theme.track
									: segMouse.containsMouse ? Theme.border
									: "transparent"

								Text {
									anchors.centerIn: parent
									text: seg.modelData.rotulo
									color: seg.ativo ? Theme.accentText : Theme.textSecondary
									font.pixelSize: 12
									font.weight: seg.ativo ? Font.DemiBold : Font.Normal
									font.family: "JetBrainsMono Nerd Font"
								}

								MouseArea {
									id: segMouse
									anchors.fill: parent
									hoverEnabled: true
									cursorShape: Qt.PointingHandCursor
									onClicked: {
										hideTimer.restart();
										if (Theme.mode === seg.modelData.modo)
											return;
										themeToggleProc.alvo = seg.modelData.modo;
										themeToggleProc.running = true;
										Theme.mode = seg.modelData.modo;
									}
								}
							}
						}
					}
				}
			}

			// ------------------------------------------------------------------
			// Equalizador (modo 8)
			// ------------------------------------------------------------------
			ColumnLayout {
				id: eqCol
				visible: root.mode === 8
				anchors.fill: parent
				anchors.margins: 14
				spacing: 8

				// cabecalho: titulo, estado do EasyEffects, preset atual
				RowLayout {
					Layout.fillWidth: true
					Layout.preferredHeight: 24
					spacing: 8

					// voltar ao volume, na mesma posicao
					Rectangle {
						id: eqBackBtn
						Layout.preferredWidth: 24
						Layout.preferredHeight: 24
						radius: 12
						color: backMouse.pressed ? Theme.track
							: backMouse.containsMouse ? Theme.surfaceHover
							: Theme.surface
						border.width: 1
						border.color: Theme.border

						Text {
							anchors.centerIn: parent
							text: ""
							color: Theme.text
							font.pixelSize: 11
							font.family: "JetBrainsMono Nerd Font"
						}

						MouseArea {
							id: backMouse
							anchors.fill: parent
							hoverEnabled: true
							cursorShape: Qt.PointingHandCursor
							onClicked: root.openVolume(root.popX)
						}
					}

					Text {
						text: "Equalizador"
						color: Theme.text
						font.pixelSize: 14
						font.weight: Font.DemiBold
						font.family: "JetBrainsMono Nerd Font"
					}

					// aviso discreto, so quando o EasyEffects esta de fato fora
					Rectangle {
						visible: !root.eqOnline
						Layout.preferredWidth: 7
						Layout.preferredHeight: 7
						radius: 3.5
						color: Theme.warning
					}

					Text {
						visible: !root.eqOnline
						text: "offline"
						color: Theme.warning
						font.pixelSize: 11
						font.family: "JetBrainsMono Nerd Font"
					}

					Item {
						Layout.fillWidth: true
					}

					// reset: zera bandas, preamp e bypass
					Rectangle {
						id: eqResetBtn
						Layout.preferredWidth: resetLabel.implicitWidth + 22
						Layout.preferredHeight: 24
						radius: height / 2
						color: resetMouse.pressed ? Theme.track
							: resetMouse.containsMouse ? Theme.surfaceHover
							: Theme.surface
						border.width: 1
						border.color: Theme.border

						Text {
							id: resetLabel
							anchors.centerIn: parent
							text: "  reset"
							color: Theme.text
							font.pixelSize: 11
							font.family: "JetBrainsMono Nerd Font"
						}

						MouseArea {
							id: resetMouse
							anchors.fill: parent
							hoverEnabled: true
							cursorShape: Qt.PointingHandCursor
							onClicked: root.eqReset()
						}
					}
				}

				// Curva interativa: 10 pontos fixos (31 Hz-16 kHz), cada um
				// arrastavel na vertical (-12..+12 dB). Eixo x log 20 Hz-20 kHz.
				// x do mouse escolhe a banda mais proxima; y vira o ganho.
				Canvas {
					id: eqCurve
					Layout.fillWidth: true
					Layout.preferredHeight: 190
					renderTarget: Canvas.Image

					property int hoverIdx: -1
					property int activeIdx: -1
					readonly property real padT: 18
					readonly property real padB: 18
					readonly property real plotH: height - padT - padB

					function xFor(f) {
						return (Math.log(f) / Math.LN10 - Math.log(20) / Math.LN10) / 3 * width;
					}
					function yFor(g) {
						return padT + plotH / 2 - Math.max(-12, Math.min(12, g)) / 12 * (plotH / 2);
					}
					function gainAt(y) {
						const g = (padT + plotH / 2 - y) / (plotH / 2) * 12;
						return Math.round(Math.max(-12, Math.min(12, g)) * 2) / 2;
					}
					function nearest(mx) {
						let best = 0, bd = 1e9;
						for (let i = 0; i < 10; i++) {
							const d = Math.abs(xFor(root.eqFreqs[i]) - mx);
							if (d < bd) { bd = d; best = i; }
						}
						return best;
					}
					function fmt(v) {
						return (v > 0 ? "+" : "") + (v === 0 ? "0" : v.toFixed(1)) + " dB";
					}

					onPaint: {
						const ctx = getContext("2d");
						const w = width, h = height;
						const top = padT, bot = padT + plotH;
						ctx.reset();
						ctx.lineWidth = 1;
						ctx.font = "9px 'JetBrainsMono Nerd Font'";

						// grade vertical: 100 Hz, 1 kHz, 10 kHz
						ctx.strokeStyle = Theme.divider;
						const marcas = [100, 1000, 10000];
						for (let i = 0; i < marcas.length; i++) {
							const gx = Math.round(xFor(marcas[i])) + 0.5;
							ctx.beginPath();
							ctx.moveTo(gx, top);
							ctx.lineTo(gx, bot);
							ctx.stroke();
						}
						// linha de 0 dB
						const y0 = Math.round(yFor(0)) + 0.5;
						ctx.strokeStyle = Theme.borderStrong;
						ctx.beginPath();
						ctx.moveTo(0, y0);
						ctx.lineTo(w, y0);
						ctx.stroke();

						// escala dB
						ctx.fillStyle = Theme.textSecondary;
						ctx.fillText("+12", 2, top + 9);
						ctx.fillText("0", 2, y0 - 3);
						ctx.fillText("-12", 2, bot - 3);

						// rotulos de frequencia, abaixo do grafico
						const g = root.eqGains;
						const foco = activeIdx >= 0 ? activeIdx : hoverIdx;
						for (let i = 0; i < 10; i++) {
							const t = root.eqLabels[i];
							ctx.fillStyle = i === foco ? Theme.text : Theme.textSecondary;
							ctx.fillText(t, xFor(root.eqFreqs[i]) - ctx.measureText(t).width / 2, h - 4);
						}

						// pontos; bordas planas ate 20 Hz / 20 kHz
						const pts = [{ x: 0, y: yFor(g[0]) }];
						for (let i = 0; i < 10; i++)
							pts.push({ x: xFor(root.eqFreqs[i]), y: yFor(g[i]) });
						pts.push({ x: w, y: yFor(g[9]) });

						const n = pts.length;
						function clampY(v) { return Math.max(top, Math.min(bot, v)); }
						function tracar() {
							ctx.moveTo(pts[0].x, pts[0].y);
							for (let i = 0; i < n - 1; i++) {
								const p0 = pts[Math.max(0, i - 1)];
								const p1 = pts[i];
								const p2 = pts[i + 1];
								const p3 = pts[Math.min(n - 1, i + 2)];
								ctx.bezierCurveTo(
									p1.x + (p2.x - p0.x) / 6, clampY(p1.y + (p2.y - p0.y) / 6),
									p2.x - (p3.x - p1.x) / 6, clampY(p2.y - (p3.y - p1.y) / 6),
									p2.x, p2.y);
							}
						}

						ctx.globalAlpha = root.eqBypass ? 0.3 : 1;

						ctx.beginPath();
						tracar();
						ctx.lineTo(w, y0);
						ctx.lineTo(0, y0);
						ctx.closePath();
						ctx.fillStyle = Qt.alpha(Theme.accent, 0.18);
						ctx.fill();

						ctx.beginPath();
						tracar();
						ctx.strokeStyle = Theme.accent;
						ctx.lineWidth = 2;
						ctx.lineJoin = "round";
						ctx.stroke();

						ctx.globalAlpha = root.eqBypass ? 0.6 : 1;

						// pontos de controle
						for (let i = 0; i < 10; i++) {
							const p = pts[i + 1];
							const ativo = i === activeIdx;
							const em = ativo || i === hoverIdx;
							if (ativo) {
								ctx.beginPath();
								ctx.arc(p.x, p.y, 11, 0, Math.PI * 2);
								ctx.fillStyle = Qt.alpha(Theme.accent, 0.25);
								ctx.fill();
							}
							ctx.beginPath();
							ctx.arc(p.x, p.y, em ? 6 : 4, 0, Math.PI * 2);
							ctx.fillStyle = Theme.accent;
							ctx.fill();
							ctx.lineWidth = 2;
							ctx.strokeStyle = Theme.background;
							ctx.stroke();
						}

						// valor do ponto em foco
						if (foco >= 0) {
							const p = pts[foco + 1];
							const t = fmt(g[foco]);
							ctx.font = "11px 'JetBrainsMono Nerd Font'";
							const tw = ctx.measureText(t).width + 12;
							let bx = Math.max(2, Math.min(w - tw - 2, p.x - tw / 2));
							let by = p.y - 30;
							if (by < 0)
								by = p.y + 14;
							ctx.beginPath();
							ctx.roundedRect(bx, by, tw, 18, 9, 9);
							ctx.fillStyle = Theme.surface;
							ctx.fill();
							ctx.lineWidth = 1;
							ctx.strokeStyle = Theme.border;
							ctx.stroke();
							ctx.fillStyle = Theme.text;
							ctx.fillText(t, bx + 6, by + 13);
						}
					}

					Connections {
						target: root
						function onEqGainsChanged() { eqCurve.requestPaint(); }
						function onEqBypassChanged() { eqCurve.requestPaint(); }
						function onModeChanged() { if (root.mode === 8) eqCurve.requestPaint(); }
					}
					Connections {
						target: Theme
						function onModeChanged() { eqCurve.requestPaint(); }
					}
					onWidthChanged: requestPaint()
					onHoverIdxChanged: requestPaint()
					onActiveIdxChanged: requestPaint()

					MouseArea {
						id: curveMouse
						anchors.fill: parent
						hoverEnabled: true
						cursorShape: Qt.PointingHandCursor

						property bool ignoreRelease: false

						function aplicar(y) {
							const i = eqCurve.activeIdx;
							if (i < 0)
								return;
							const v = eqCurve.gainAt(y);
							if (v !== root.eqGains[i])
								root.eqSetBand(i, v, false);
						}

						onPressed: function (m) {
							ignoreRelease = false;
							eqCurve.activeIdx = eqCurve.nearest(m.x);
							root.eqDragging = true;
							aplicar(m.y);
						}
						onPositionChanged: function (m) {
							if (pressed && !ignoreRelease)
								aplicar(m.y);
							else
								eqCurve.hoverIdx = eqCurve.nearest(m.x);
						}
						onExited: eqCurve.hoverIdx = -1
						onReleased: {
							const i = eqCurve.activeIdx;
							if (!ignoreRelease && i >= 0)
								root.eqSetBand(i, root.eqGains[i], true);
							ignoreRelease = false;
							root.eqDragging = false;
							eqCurve.activeIdx = -1;
						}
						onDoubleClicked: function (m) {
							const i = eqCurve.nearest(m.x);
							ignoreRelease = true;
							root.eqSetBand(i, 0, true);
							root.eqDragging = false;
							eqCurve.activeIdx = -1;
						}
						onWheel: function (w) {
							const i = eqCurve.nearest(w.x);
							const v = Math.max(-12, Math.min(12,
								root.eqGains[i] + (w.angleDelta.y > 0 ? 0.5 : -0.5)));
							eqCurve.hoverIdx = i;
							root.eqSetBand(i, v, true);
						}
					}
				}

				// preamp + liga/desliga
				RowLayout {
					Layout.fillWidth: true
					Layout.preferredHeight: 26
					spacing: 10

					Text {
						text: "preamp"
						color: Theme.textSecondary
						font.pixelSize: 12
						font.family: "JetBrainsMono Nerd Font"
					}

					MacSlider {
						id: preSlider
						Layout.fillWidth: true
						from: -12
						to: 12
						stepSize: 0.5
						value: root.eqPreamp

						onPressedChanged: {
							root.eqDragging = pressed;
							hideTimer.restart();
						}
						onDragged: function (v) {
							root.eqSetPreamp(v, false);
						}
						onCommitted: function (v) {
							root.eqDragging = false;
							root.eqSetPreamp(v, true);
						}
					}

					Text {
						Layout.preferredWidth: 52
						text: (root.eqPreamp > 0 ? "+" : "") + root.eqPreamp.toFixed(1) + " dB"
						color: Theme.textSecondary
						font.pixelSize: 12
						font.family: "JetBrainsMono Nerd Font"
						horizontalAlignment: Text.AlignRight
					}

					Rectangle {
						Layout.preferredWidth: 1
						Layout.preferredHeight: 16
						color: Theme.divider
					}

					Text {
						text: "EQ"
						color: Theme.textSecondary
						font.pixelSize: 12
						font.family: "JetBrainsMono Nerd Font"
					}

					// ligado = EQ ativo (bypass desligado)
					MacSwitch {
						ligado: !root.eqBypass
						onToggled: root.eqSetBypass(!root.eqBypass)
					}
				}

				// presets: setas rolam a lista; o preset ativo e mantido visivel
				RowLayout {
					Layout.fillWidth: true
					Layout.preferredHeight: 28
					spacing: 6

					Text {
						visible: root.eqPresets.length === 0
						text: "nenhum preset"
						color: Theme.textSecondary
						font.pixelSize: 12
						font.family: "JetBrainsMono Nerd Font"
					}

					Repeater {
						model: root.eqPresets.length > 0 ? [-1] : []
						delegate: Rectangle {
							id: presetPrev
							required property int modelData
							readonly property bool habilitado: !presetList.atXBeginning
							Layout.preferredWidth: 26
							Layout.preferredHeight: 26
							radius: 13
							opacity: habilitado ? 1 : 0.35
							color: prevMouse.pressed && habilitado ? Theme.track
								: prevMouse.containsMouse && habilitado ? Theme.surfaceHover
								: Theme.surface
							border.width: 1
							border.color: Theme.border

							Text {
								anchors.centerIn: parent
								text: ""
								color: Theme.text
								font.pixelSize: 14
								font.family: "JetBrainsMono Nerd Font"
							}
							MouseArea {
								id: prevMouse
								anchors.fill: parent
								hoverEnabled: true
								cursorShape: presetPrev.habilitado ? Qt.PointingHandCursor : Qt.ArrowCursor
								onClicked: if (presetPrev.habilitado) presetList.rolar(-1)
							}
						}
					}

					ListView {
						id: presetList
						Layout.fillWidth: true
						Layout.fillHeight: true
						visible: root.eqPresets.length > 0
						orientation: ListView.Horizontal
						spacing: 6
						clip: true
						model: root.eqPresets
						boundsBehavior: Flickable.StopAtBounds

						// Rola ~70% da largura visivel, dentro dos limites.
						function rolar(dir) {
							const min = originX;
							const max = Math.max(min, originX + contentWidth - width);
							const alvo = Math.max(min, Math.min(max,
								contentX + dir * width * 0.7));
							scrollAnim.stop();
							scrollAnim.from = contentX;
							scrollAnim.to = alvo;
							scrollAnim.start();
						}

						function mostrarAtivo() {
							const i = root.eqPresets.indexOf(root.eqPreset);
							if (i >= 0)
								positionViewAtIndex(i, ListView.Contain);
						}

						NumberAnimation {
							id: scrollAnim
							target: presetList
							property: "contentX"
							duration: 180
							easing.type: Easing.OutCubic
						}

						onCountChanged: Qt.callLater(mostrarAtivo)
						onWidthChanged: Qt.callLater(mostrarAtivo)
						Connections {
							target: root
							function onEqPresetChanged() { Qt.callLater(presetList.mostrarAtivo); }
							function onModeChanged() {
								if (root.mode === 8)
									Qt.callLater(presetList.mostrarAtivo);
							}
						}

						delegate: Rectangle {
							id: presetBtn
							required property string modelData
							readonly property bool ativo: modelData === root.eqPreset

							height: 26
							y: 1
							width: presetLabel.implicitWidth + 22
							radius: height / 2
							color: ativo ? Theme.accent
								: presetMouse.pressed ? Theme.track
								: presetMouse.containsMouse ? Theme.surfaceHover
								: Theme.surface
							border.width: ativo ? 0 : 1
							border.color: Theme.border

							Text {
								id: presetLabel
								anchors.centerIn: parent
								text: presetBtn.modelData
								color: presetBtn.ativo ? Theme.accentText : Theme.textSecondary
								font.pixelSize: 12
								font.family: "JetBrainsMono Nerd Font"
							}

							MouseArea {
								id: presetMouse
								anchors.fill: parent
								hoverEnabled: true
								cursorShape: Qt.PointingHandCursor
								onClicked: root.eqLoadPreset(presetBtn.modelData)
							}
						}
					}

					Repeater {
						model: root.eqPresets.length > 0 ? [1] : []
						delegate: Rectangle {
							id: presetNext
							required property int modelData
							readonly property bool habilitado: !presetList.atXEnd
							Layout.preferredWidth: 26
							Layout.preferredHeight: 26
							radius: 13
							opacity: habilitado ? 1 : 0.35
							color: nextMouse.pressed && habilitado ? Theme.track
								: nextMouse.containsMouse && habilitado ? Theme.surfaceHover
								: Theme.surface
							border.width: 1
							border.color: Theme.border

							Text {
								anchors.centerIn: parent
								text: ""
								color: Theme.text
								font.pixelSize: 14
								font.family: "JetBrainsMono Nerd Font"
							}
							MouseArea {
								id: nextMouse
								anchors.fill: parent
								hoverEnabled: true
								cursorShape: presetNext.habilitado ? Qt.PointingHandCursor : Qt.ArrowCursor
								onClicked: if (presetNext.habilitado) presetList.rolar(1)
							}
						}
					}
				}
			}

			// ------------------------------------------------------------------
			// Bateria e perfil de energia
			// ------------------------------------------------------------------
			// Cada perfil e uma LINHA, e nao um slider de 0 a 100. Sao tres
			// posicoes discretas, nao um continuo: um slider aqui seria
			// bonito e mentiria, porque "70%" nao existe neste TLP.
			//
			// O cabecalho junta carga e fonte. Com o carregador e um raio;
			// na bateria, uma bateria -- que e o unico jeito de diferenciar
			// "100% e estou bem" de "100% e carregando".
			ColumnLayout {
				id: batCol
				visible: root.mode === 6
				anchors.fill: parent
				anchors.margins: 16
				spacing: 12

				RowLayout {
					spacing: 12
					Layout.fillWidth: true

					// nf-md-battery-charging / nf-md-battery. O glifo muda
					// com a fonte, que e a informacao util.
					Text {
						Layout.preferredWidth: 22
						text: root.bateria.fonte === "AC" ? "\uf1b6" : "\uf1b3"
						color: root.bateria.fonte === "AC" ? Theme.success : Theme.warning
						font.pixelSize: 18
						font.family: "JetBrainsMono Nerd Font"
					}

					ColumnLayout {
						spacing: 1
						Layout.fillWidth: true

						Text {
							Layout.fillWidth: true
							text: (root.bateria.carga !== undefined
								? root.bateria.carga : 0) + "%"
								+ (root.bateria.status === "Full" ? " · cheia"
									: root.bateria.status === "Charging" ? " · carregando"
									: root.bateria.status === "Discharging" ? " · na bateria"
									: "")
							color: Theme.text
							font.pixelSize: 15
							font.weight: Font.DemiBold
							font.family: "JetBrainsMono Nerd Font"
						}

						// O epp e a letra que o TLP escreve no
						// energy_performance_preference. Nome crivel para
						// ninguem, mas e ele que mostra o que mudou de
						// verdade ao trocar de perfil.
						Text {
							Layout.fillWidth: true
							text: root.bateria.fonte === "AC" ? "no carregador" : "na bateria"
								+ (root.bateria.epp ? " · epp " + root.bateria.epp : "")
							color: Theme.textMuted
							font.pixelSize: 10
							font.family: "JetBrainsMono Nerd Font"
							elide: Text.ElideRight
						}
					}
				}

				// As tres linhas de perfil. Repetidor sobre o array que o
				// battery.sh mandou -- a ordem e do TLP (performance,
				// balanced, power-saver), nao alfabetica.
				Repeater {
					model: root.bateria.perfis || []

					delegate: Rectangle {
						id: perfilLinha
						required property var modelData

						readonly property bool ativo: modelData.id === root.bateria.perfil

						Layout.fillWidth: true
						Layout.preferredHeight: 46
						radius: 9
						// A linha ativa tem fundo; as outras, nao. Sem
						// borda para ninguem: o preenchimento ja diz
						// qual vale, e contorno seria ruido.
						color: ativo ? Theme.surface : "transparent"
						border.width: ativo ? 1 : 0
						border.color: Theme.borderStrong

						// Enquanto o TLP aplica (cerca de 1s de sudo), o
						// painel esmaece e ignora clique: dois cliques
						// rapidos subiriam dois `sudo -n tlp` e o segundo
						// brigaria com o primeiro.
						opacity: root.aplicandoPerfil ? 0.5 : 1

						Behavior on opacity {
							NumberAnimation {
								duration: 140
								easing.type: Easing.OutCubic
							}
						}

						MouseArea {
							anchors.fill: parent
							cursorShape: Qt.PointingHandCursor
							enabled: !root.aplicandoPerfil

							onClicked: {
								hideTimer.stop();
								root.aplicandoPerfil = true;
								root.applyPerfil(perfilLinha.modelData.id);
							}
						}

						RowLayout {
							anchors.fill: parent
							anchors.leftMargin: 12
							anchors.rightMargin: 12
							spacing: 10

							// O check so na linha ativa. Reservado
							// (largura fixa) nas outras para o nome nao
							// pular de coluna quando o perfil muda.
							Text {
								Layout.preferredWidth: 16
								text: "\uf00c"
								visible: perfilLinha.ativo
								color: Theme.success
								font.pixelSize: 12
								font.family: "JetBrainsMono Nerd Font"
							}

							ColumnLayout {
								spacing: 0
								Layout.fillWidth: true

								Text {
									Layout.fillWidth: true
									text: perfilLinha.modelData.nome
									color: perfilLinha.ativo ? Theme.text : Theme.textSecondary
									font.pixelSize: 13
									font.weight: perfilLinha.ativo ? Font.DemiBold : Font.Normal
									font.family: "JetBrainsMono Nerd Font"
								}

								Text {
									Layout.fillWidth: true
									text: perfilLinha.modelData.nota
									color: Theme.textMuted
									font.pixelSize: 10
									font.family: "JetBrainsMono Nerd Font"
									elide: Text.ElideRight
								}
							}
						}
					}
				}
			}

			// ------------------------------------------------------------
			// Bluetooth
			// ------------------------------------------------------------
			Column {
				id: btCol
				visible: root.mode === 7
				anchors.fill: parent
				anchors.margins: 16
				spacing: 10

				// Titulo + chave do radio.
				Item {
					width: parent.width
					height: 30

					Text {
						anchors.left: parent.left
						anchors.verticalCenter: parent.verticalCenter
						text: "Bluetooth"
						color: Theme.text
						font.pixelSize: 13
						font.weight: Font.DemiBold
						font.family: "JetBrainsMono Nerd Font"
					}

					// Nf-md-bluetooth. Enquanto o adaptador nao chegou,
					// o painel diz "ligando" em vez de mostrar lista
					// vazia -- que pareceria falha.
					Text {
						anchors.left: parent.left
						anchors.leftMargin: 118
						anchors.verticalCenter: parent.verticalCenter
						text: root.btPronto ? "\uf293"
							: "\uf1b6"
						color: root.btPronto && root.btLigado
							? Theme.accent : Theme.textMuted
						font.pixelSize: 13
						font.family: "JetBrainsMono Nerd Font"
					}

					Text {
						anchors.right: chave.left
						anchors.rightMargin: 10
						anchors.verticalCenter: parent.verticalCenter
						text: !root.btPronto ? "ligando"
							: (root.btLigado ? "ligado" : "desligado")
						color: Theme.textSecondary
						font.pixelSize: 10
						font.family: "JetBrainsMono Nerd Font"
					}

					MacSwitch {
						id: chave
						anchors.right: parent.right
						anchors.verticalCenter: parent.verticalCenter
						ligado: root.btLigado && root.btPronto
						enabled: root.btPronto
						onToggled: root.alternarRadio()
					}
				}

				// Busca. Sumi quando o radio esta desligado: o BlueZ
				// recusa com NotReady, e um botao que so da erro nao
				// ajuda ninguem.
				Rectangle {
					id: buscaLinha
					width: parent.width
					height: root.btLigado ? 38 : 0
					visible: height > 0
					radius: 9
					color: buscaMa.pressed ? Theme.surface : "transparent"
					border.width: 1
					border.color: Theme.borderSubtle

					Behavior on height {
						NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
					}

					Text {
						anchors.left: parent.left
						anchors.leftMargin: 12
						anchors.verticalCenter: parent.verticalCenter
						text: root.btEscaneando
							? "buscando..."
							: "buscar dispositivos"
						color: root.btEscaneando ? Theme.textMuted : Theme.accent
						font.pixelSize: 11
						font.family: "JetBrainsMono Nerd Font"
					}

					MouseArea {
						id: buscaMa
						anchors.fill: parent
						enabled: root.btLigado && !root.btEscaneando
						cursorShape: Qt.PointingHandCursor
						onClicked: root.buscarDispositivos()
					}
				}

				// Sem radio: mensagem, e nao lista vazia.
				Text {
					width: parent.width
					visible: root.btPronto && !root.btLigado
					text: "Bluetooth desligado"
					color: Theme.textMuted
					font.pixelSize: 11
					font.family: "JetBrainsMono Nerd Font"
				}

				Text {
					width: parent.width
					visible: root.btPronto && root.btLigado
							&& btModel.count === 0
					text: root.btEscaneando
						? "procurando aparelhos..."
						: "nenhum aparelho pareado"
					color: Theme.textMuted
					font.pixelSize: 11
					font.family: "JetBrainsMono Nerd Font"
				}

				// Dispositivos. ListView com teto de 6 linhas e rolagem:
				// a altura do painel ja foi calculada com esse teto.
				ListView {
					width: parent.width
					height: Math.min(btModel.count, 6) * 52
					visible: height > 0
					model: btModel
					clip: true
					boundsBehavior: Flickable.StopAtBounds

					delegate: Rectangle {
						id: disp

						required property string addr
						required property string nome
						required property int estado
						required property int bat

						readonly property bool ativo: estado === 1
						readonly property bool mexendo: estado === 2 || estado === 3

						width: btCol.width
						height: 50
						radius: 9
						color: linhaMa.pressed ? Theme.surface : "transparent"
						border.width: 1
						border.color: ativo ? Theme.borderAccent : Theme.borderSubtle

						// Esmaece enquanto o BlueZ trabalha. Sem Behavior o
						// clique parece nao ter pegado.
						Behavior on opacity { NumberAnimation { duration: 140 } }
						opacity: mexendo ? 0.45 : 1

						Text {
							anchors.left: parent.left
							anchors.leftMargin: 12
							anchors.verticalCenter: parent.verticalCenter
							text: "\uf293"
							color: parent.ativo ? Theme.accent : Theme.textMuted
							font.pixelSize: 13
							font.family: "JetBrainsMono Nerd Font"
						}

						Column {
							anchors.left: parent.left
							anchors.leftMargin: 36
							anchors.right: dirTexto.left
							anchors.rightMargin: 10
							anchors.verticalCenter: parent.verticalCenter
							spacing: 2

							Text {
								width: parent.width
								text: disp.nome
								color: Theme.text
								font.pixelSize: 12
								font.family: "JetBrainsMono Nerd Font"
								elide: Text.ElideRight
							}

							Text {
								width: parent.width
								// O estado vem do enum do quickshell: 1 ligado,
								// 2 desligando, 3 conectando.
								text: disp.ativo ? "conectado"
									: (disp.mexendo
										? root._btEstados[disp.estado]
										: "toque para conectar")
								color: disp.ativo ? Theme.success : Theme.textMuted
								font.pixelSize: 10
								font.family: "JetBrainsMono Nerd Font"
								elide: Text.ElideRight
							}
						}

						Text {
							id: dirTexto
							anchors.right: parent.right
							anchors.rightMargin: 12
							anchors.verticalCenter: parent.verticalCenter
							// -1 e o que o modulo devolve quando o aparelho
							// nao reporta bateria. Mostrar 0% seria mentira.
							visible: disp.bat >= 0
							text: disp.bat + "%"
							color: Theme.textMuted
							font.pixelSize: 11
							font.family: "JetBrainsMono Nerd Font"
						}

						MouseArea {
							id: linhaMa
							anchors.fill: parent
							enabled: root.btLigado && !parent.mexendo
							cursorShape: Qt.PointingHandCursor
							onClicked: root.acionarDispositivo(disp.addr)
						}
					}
				}
			}
			}
		}
	}

	// ------------------------------------------------------------------
	// Toast
	// ------------------------------------------------------------------
	// Janela SEPARADA da do popup, e nao um modo a mais. Motivo concreto:
	// as duas precisam estar abertas ao mesmo tempo -- o popup de recursos
	// nao pode fechar porque chegou uma notificacao -- e a janela do popup
	// tem um unico `mode` com `height: root.alturaPainel()` e `screen`.
	// Embutir aqui mexeria nos dois.
	PanelWindow {
		id: toastWindow
		visible: root.toasts.length > 0
		screen: root.telaDoCursor
		exclusionMode: ExclusionMode.Ignore
		aboveWindows: true
		// Sem `screen` a janela vai para a tela padrao. A notificacao
		// pode ter vindo de qualquer um, entao centralizar na tela onde
		// o mouse esta e o comportamento menos surpresa.

		anchors {
			top: true
			left: true
			right: true
		}

		margins {
			top: 44
		}

		color: "transparent"
		implicitHeight: toastsCol.implicitHeight + 8

		Column {
			id: toastsCol
			anchors.horizontalCenter: parent.horizontalCenter
			spacing: 8
			width: 340

			Repeater {
				model: toastModel

				delegate: Item {
					required property string appName
					required property string summary
					required property string body
					// id do cartao, para o clique saber qual saiu
					id: toastItem
					required property int index

					width: 340
					// Cartao com fundo solido atras. O DropShadow do
					// painel recortaria: aqui a janela e so do
					// tamanho dos cards, sem folga.
					height: toastCol.implicitHeight + 24

					Rectangle {
						z: -1
						anchors.fill: parent
						radius: 12
						color: Theme.background
						border.width: 1
						border.color: Theme.border
					}

					Column {
						id: toastCol
						anchors.left: parent.left
						anchors.right: parent.right
						anchors.top: parent.top
						anchors.margins: 12
						spacing: 2

						// App: pequeno e cinza, como no macOS. Some
						// quando vazio -- nem toda notificacao tem.
						Text {
							width: parent.width
							text: toastItem.appName
							visible: text !== ""
							color: Theme.textMuted
							font.pixelSize: 10
							font.family: "JetBrainsMono Nerd Font"
							elide: Text.ElideRight
						}

						Text {
							width: parent.width
							text: toastItem.summary
							color: Theme.text
							font.pixelSize: 13
							font.weight: Font.DemiBold
							font.family: "JetBrainsMono Nerd Font"
							elide: Text.ElideRight
						}

						Text {
							width: parent.width
							text: toastItem.body
							visible: text !== ""
							color: Theme.textSecondary
							font.pixelSize: 11
							font.family: "JetBrainsMono Nerd Font"
							wrapMode: Text.WordWrap
							maximumLineCount: 2
							elide: Text.ElideRight
						}
					}

					// Clique em qualquer lugar do card abre a lista
					// inteira e joga o toast fora -- e o que o
					// Notification Center faz.
					MouseArea {
						anchors.fill: parent
						cursorShape: Qt.PointingHandCursor
						onClicked: {
							root.toasts = [];
							root.reconstruirToasts();
							toastTimer.stop();
							root.openNotifications();
						}
					}
				}
			}
		}
	}
}
