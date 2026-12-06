pragma Singleton

import QtQuick

// Nao Perturbe compartilhado entre a barra (shell.qml) e o
// NotificationServer (PopupShell.qml), que sao componentes distintos no
// mesmo processo. Singleton em vez de arquivo de estado: o FileView
// entregava text() defasado no fileChanged.
QtObject {
	property bool enabled: false
}
