/*
 * EqBand.qml — uma banda do equalizador: slider vertical -12..+12 dB.
 *
 * Como MacSwitch, so desenha: `value` vem de fora e nunca e atribuido
 * aqui. Arrastar emite `moved` (a cada passo, ja arredondado) e soltar
 * emite `committed`; quem escuta decide o que escrever. Duplo clique
 * volta a 0 dB. A roda do mouse ajusta de 0,5 em 0,5.
 */
import QtQuick

Item {
	id: band

	property real value: 0
	property string rotulo: ""
	property real from: -12
	property real to: 12
	property real step: 0.5

	signal moved(real v)
	signal committed(real v)

	implicitWidth: 44
	implicitHeight: 150

	readonly property bool hover: area.containsMouse || area.pressed
	readonly property real trackTop: dbText.height + 6
	readonly property real trackBottom: height - freqText.height - 6
	readonly property real trackLen: Math.max(1, trackBottom - trackTop)

	function _fmt(v) {
		if (v === 0)
			return "0";
		return (v > 0 ? "+" : "") + v.toFixed(1);
	}

	function _yFor(v) {
		const t = (band.to - v) / (band.to - band.from);
		return band.trackTop + t * band.trackLen;
	}

	function _valueAt(y) {
		const t = Math.max(0, Math.min(1, (y - band.trackTop) / band.trackLen));
		const raw = band.to - t * (band.to - band.from);
		return Math.round(raw / band.step) * band.step;
	}

	// valor em dB, no topo
	Text {
		id: dbText
		anchors.horizontalCenter: parent.horizontalCenter
		y: 0
		text: band._fmt(band.value)
		color: (band.hover || band.value !== 0) ? Theme.text : Theme.textSecondary
		font.pixelSize: 10
		font.family: "JetBrainsMono Nerd Font"
	}

	// trilho
	Rectangle {
		id: trilho
		anchors.horizontalCenter: parent.horizontalCenter
		y: band.trackTop
		width: 4
		height: band.trackLen
		radius: 2
		color: Theme.track
	}

	// linha do zero
	Rectangle {
		anchors.horizontalCenter: parent.horizontalCenter
		y: band._yFor(0) - 0.5
		width: 16
		height: 1
		color: Theme.borderStrong
	}

	// preenchimento do zero ate o handle
	Rectangle {
		anchors.horizontalCenter: parent.horizontalCenter
		y: Math.min(band._yFor(0), band._yFor(band.value))
		width: 4
		height: Math.abs(band._yFor(band.value) - band._yFor(0))
		radius: 2
		color: Theme.accent
	}

	// handle
	Rectangle {
		anchors.horizontalCenter: parent.horizontalCenter
		y: band._yFor(band.value) - height / 2
		width: area.pressed ? 16 : 14
		height: width
		radius: width / 2
		color: area.pressed ? Theme.knobPressed : Theme.knob
		border.width: Theme.dark ? 0 : 1
		border.color: Theme.borderStrong
	}

	// frequencia, embaixo
	Text {
		id: freqText
		anchors.horizontalCenter: parent.horizontalCenter
		anchors.bottom: parent.bottom
		text: band.rotulo
		color: Theme.textSecondary
		font.pixelSize: 10
		font.family: "JetBrainsMono Nerd Font"
	}

	MouseArea {
		id: area
		anchors.fill: parent
		hoverEnabled: true
		cursorShape: Qt.PointingHandCursor
		acceptedButtons: Qt.LeftButton

		property bool ignoreRelease: false

		onPressed: function (m) {
			ignoreRelease = false;
			band.moved(band._valueAt(m.y));
		}
		onPositionChanged: function (m) {
			if (pressed && !ignoreRelease)
				band.moved(band._valueAt(m.y));
		}
		onReleased: {
			if (ignoreRelease) {
				ignoreRelease = false;
				return;
			}
			band.committed(band.value);
		}
		onDoubleClicked: {
			ignoreRelease = true;
			band.moved(0);
			band.committed(0);
		}
		onWheel: function (w) {
			const v = Math.max(band.from, Math.min(band.to,
				band.value + (w.angleDelta.y > 0 ? band.step : -band.step)));
			band.moved(v);
			band.committed(v);
		}
	}
}
