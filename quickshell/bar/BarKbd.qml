pragma Singleton

import QtQuick

// Registro dos modulos da barra para navegacao por teclado. Os modulos
// se registram no Component.onCompleted; a barra ordena por x na tela.
QtObject {
	property var items: []
}
