import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// A filled button drawn with a plain rectangle. Material's own filled
// background relies on a shader effect the software renderer can't paint.
Button {
    id: control
    property bool primary: true
    Material.elevation: 0
    focusPolicy: Qt.NoFocus
    leftPadding: 16
    rightPadding: 16
    topPadding: 8
    bottomPadding: 8
    topInset: 0
    bottomInset: 0
    implicitHeight: 36

    contentItem: Text {
        text: control.text
        font: control.font
        color: !control.enabled ? "#6b6b72" : control.primary ? theme.accentForeground : "#e7e7ea"
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        textFormat: Text.PlainText
    }
    background: Rectangle {
        radius: Math.min(4, theme.radius)
        color: !control.enabled ? "#232327"
             : control.primary ? (control.down ? Qt.darker(theme.accent, 1.2) : control.hovered ? Qt.lighter(theme.accent, 1.1) : theme.accent)
             : (control.down ? "#2e2e33" : control.hovered ? "#29292e" : "#232327")
    }
}
