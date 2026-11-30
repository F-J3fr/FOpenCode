import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 820
    height: 900
    minimumWidth: 480
    minimumHeight: 420
    visible: true
    title: chat.model ? "FOpenCode · " + shortName(chat.model) : "FOpenCode"
    color: "#0e0e10"

    Material.theme: Material.Dark
    Material.accent: theme.accent
    Material.roundedScale: theme.radius

    readonly property color surface: "#18181b"
    readonly property color line: "#2a2a2e"
    readonly property color ink: "#e7e7ea"
    readonly property color dim: "#8b8b93"
    property bool helpVisible: false

    function shortName(name) { return name.replace(/^.*\//, "") }
    function num(n) { return Number(n).toLocaleString(Qt.locale(), 'f', 0) }
    // Splits a reply into prose and fenced code blocks. A fence still open
    // while the reply streams counts as code up to the end.
    function segments(text) {
        const out = []
        const fence = /^```([^\n`]*)\n?/gm
        let at = 0, m
        while ((m = fence.exec(text)) !== null) {
            if (m.index > at && text.slice(at, m.index).trim() !== "")
                out.push({ code: false, lang: "", text: text.slice(at, m.index) })
            const start = m.index + m[0].length
            const close = text.indexOf("\n```", start)
            const end = close < 0 ? text.length : close
            out.push({ code: true, lang: m[1].trim(), text: text.slice(start, end) })
            if (close < 0) { at = text.length; break }
            at = close + 4
            const eol = text.indexOf("\n", at)
            at = eol < 0 ? text.length : eol + 1
            fence.lastIndex = at
        }
        if (at < text.length && text.slice(at).trim() !== "")
            out.push({ code: false, lang: "", text: text.slice(at) })
        return out
    }

    function submit() {
        if (chat.busy || input.text.trim() === "")
            return
        messages.stick = true
        chat.send(input.text)
        input.clear()
    }

    Shortcut { sequences: ["F1", "Ctrl+/"]; context: Qt.ApplicationShortcut; onActivated: win.helpVisible = !win.helpVisible }
    Shortcut { sequence: "Ctrl+Q"; context: Qt.ApplicationShortcut; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+N"; context: Qt.ApplicationShortcut; onActivated: { chat.clear(); input.forceActiveFocus() } }
    Shortcut { sequence: "Ctrl+T"; context: Qt.ApplicationShortcut; onActivated: chat.think = !chat.think }
    Shortcut {
        sequence: "Esc"; context: Qt.ApplicationShortcut
        onActivated: win.helpVisible ? win.helpVisible = false : chat.stop()
    }

    // Right-to-left languages mirror the window; the Translator sets the
    // application's layout direction.
    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // Header: model, thinking, new chat.
            RowLayout {
                Layout.fillWidth: true
                Layout.margins: 10
                spacing: 8

                ComboBox {
                    id: modelBox
                    Layout.fillWidth: true
                    Layout.maximumWidth: 460
                    flat: true
                    model: chat.models
                    currentIndex: chat.models.indexOf(chat.model)
                    displayText: chat.model ? win.shortName(chat.model) : qsTr("No model")
                    enabled: !chat.busy
                    onActivated: chat.model = currentText
                    focusPolicy: Qt.NoFocus
                }
                Item { Layout.fillWidth: true }
                Switch {
                    text: qsTr("Think")
                    checked: chat.think
                    onToggled: chat.think = checked
                    focusPolicy: Qt.NoFocus
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Let the model reason before answering (Ctrl+T)")
                }
                ToolButton {
                    text: qsTr("New chat")
                    focusPolicy: Qt.NoFocus
                    onClicked: { chat.clear(); input.forceActiveFocus() }
                }
            }
            Rectangle { Layout.fillWidth: true; height: 1; color: win.line }

            // Conversation.
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                Column {
                    anchors.centerIn: parent
                    spacing: 6
                    visible: messages.count === 0
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: qsTr("Ask anything")
                        color: win.ink
                        font.pixelSize: 22
                        textFormat: Text.PlainText
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: qsTr("Enter sends · Shift+Enter adds a line · F1 for shortcuts")
                        color: win.dim
                        textFormat: Text.PlainText
                    }
                }

                ListView {
                    id: messages
                    anchors.fill: parent
                    clip: true
                    model: chat
                    spacing: 4
                    topMargin: 12
                    bottomMargin: 12
                    boundsBehavior: Flickable.StopAtBounds
                    reuseItems: true
                    ScrollBar.vertical: ScrollBar {}

                    // Follow the reply as it streams, unless the reader has
                    // scrolled up to look at something.
                    property bool stick: true
                    onMovementEnded: stick = atYEnd
                    onContentHeightChanged: if (stick) Qt.callLater(positionViewAtEnd)

                    delegate: Item {
                        id: row
                        required property string author
                        required property string content
                        required property string thinking
                        required property int thinkingTokens
                        required property bool streaming
                        property bool showThinking: false
                        readonly property var segs: author === "user" ? [] : win.segments(content)

                        width: ListView.view.width
                        height: author === "user" ? bubble.height + 12 : reply.height + 12

                        // The user's message: a bubble on the trailing side.
                        Rectangle {
                            id: bubble
                            visible: row.author === "user"
                            anchors.right: parent.right
                            anchors.rightMargin: 16
                            anchors.top: parent.top
                            anchors.topMargin: 6
                            width: Math.min(userText.implicitWidth + 28, row.width * 0.78)
                            height: userText.implicitHeight + 20
                            radius: theme.radius
                            color: win.surface
                            border.color: win.line

                            TextEdit {
                                id: userText
                                anchors.fill: parent
                                anchors.margins: 10
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                text: row.author === "user" ? row.content : ""
                                textFormat: TextEdit.PlainText
                                wrapMode: TextEdit.Wrap
                                readOnly: true
                                selectByMouse: true
                                color: win.ink
                                selectionColor: theme.accent
                                selectedTextColor: theme.accentForeground
                                font.pixelSize: 15
                            }
                        }

                        // The model's reply: thinking folded away, then the
                        // answer as Markdown.
                        Column {
                            id: reply
                            visible: row.author !== "user"
                            x: 20
                            y: 6
                            width: row.width - 40
                            spacing: 8

                            Text {
                                visible: row.thinking !== ""
                                text: (row.showThinking ? "▾ " : "▸ ")
                                      + (row.streaming && row.content === "" ? qsTr("Thinking… · %n tokens", "", row.thinkingTokens)
                                                                             : qsTr("Thought · %n tokens", "", row.thinkingTokens))
                                color: win.dim
                                textFormat: Text.PlainText
                                font.pixelSize: 13
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: row.showThinking = !row.showThinking
                                }
                            }
                            // Only laid out when opened, so long reasoning
                            // costs nothing while it streams.
                            Loader {
                                active: row.showThinking && row.thinking !== ""
                                visible: active
                                width: reply.width
                                sourceComponent: TextEdit {
                                    width: reply.width
                                    text: row.thinking
                                    textFormat: TextEdit.PlainText
                                    wrapMode: TextEdit.Wrap
                                    readOnly: true
                                    selectByMouse: true
                                    color: win.dim
                                    selectionColor: theme.accent
                                    selectedTextColor: theme.accentForeground
                                    font.pixelSize: 13
                                    leftPadding: 10
                                    Rectangle { width: 2; height: parent.height; color: win.line }
                                }
                            }
                            Text {
                                visible: row.streaming && row.content === "" && row.thinking === ""
                                text: "…"
                                color: win.dim
                                font.pixelSize: 15
                            }
                            // Prose as Markdown; code in its own panel that
                            // scrolls sideways instead of running off the edge.
                            // The Repeater counts segments, so streaming text
                            // updates the panels in place rather than
                            // rebuilding them.
                            Repeater {
                                model: row.segs.length
                                delegate: Loader {
                                    required property int index
                                    readonly property var seg: row.segs[index] || { code: false, lang: "", text: "" }
                                    width: reply.width
                                    sourceComponent: seg.code ? codeBlock : prose
                                }
                            }
                            Component {
                                id: prose
                                TextEdit {
                                    width: reply.width
                                    text: parent ? parent.seg.text : ""
                                    textFormat: TextEdit.MarkdownText
                                    wrapMode: TextEdit.Wrap
                                    readOnly: true
                                    selectByMouse: true
                                    color: win.ink
                                    selectionColor: theme.accent
                                    selectedTextColor: theme.accentForeground
                                    font.pixelSize: 15
                                }
                            }
                            Component {
                                id: codeBlock
                                Rectangle {
                                    id: panel
                                    readonly property var seg: parent ? parent.seg : { lang: "", text: "" }
                                    width: reply.width
                                    height: codeHeader.height + codeView.height
                                    radius: theme.radius
                                    color: "#141416"
                                    border.color: win.line
                                    RowLayout {
                                        id: codeHeader
                                        width: parent.width
                                        height: 30
                                        Text {
                                            Layout.leftMargin: 12
                                            text: panel.seg.lang || qsTr("code")
                                            color: win.dim
                                            font.pixelSize: 12
                                            textFormat: Text.PlainText
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            id: copyLabel
                                            Layout.rightMargin: 12
                                            property bool copied: false
                                            text: copied ? qsTr("Copied") : qsTr("Copy")
                                            color: copyArea.containsMouse ? win.ink : win.dim
                                            font.pixelSize: 12
                                            textFormat: Text.PlainText
                                            MouseArea {
                                                id: copyArea
                                                anchors.fill: parent
                                                anchors.margins: -6
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: { chat.copy(panel.seg.text.replace(/\n$/, "")); copyLabel.copied = true; copyReset.restart() }
                                            }
                                            Timer { id: copyReset; interval: 1500; onTriggered: copyLabel.copied = false }
                                        }
                                    }
                                    Rectangle { y: codeHeader.height - 1; width: parent.width; height: 1; color: win.line }
                                    Flickable {
                                        id: codeView
                                        y: codeHeader.height
                                        width: parent.width
                                        height: code.implicitHeight + 20
                                        contentWidth: code.implicitWidth + 28
                                        flickableDirection: Flickable.HorizontalFlick
                                        boundsBehavior: Flickable.StopAtBounds
                                        clip: true
                                        ScrollBar.horizontal: ScrollBar { policy: codeView.contentWidth > codeView.width ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
                                        TextEdit {
                                            id: code
                                            x: 14
                                            y: 10
                                            text: panel.seg.text.replace(/\n$/, "")
                                            textFormat: TextEdit.PlainText
                                            readOnly: true
                                            selectByMouse: true
                                            color: win.ink
                                            selectionColor: theme.accent
                                            selectedTextColor: theme.accentForeground
                                            font.family: "monospace"
                                            font.pixelSize: 13
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Problems are said in the window, not hidden.
            Rectangle {
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                visible: chat.error !== ""
                height: errorText.implicitHeight + 16
                radius: theme.radius
                color: "#2a1416"
                border.color: "#5c2a2e"
                Text {
                    id: errorText
                    anchors.fill: parent
                    anchors.margins: 8
                    text: chat.error
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: "#f0b4b8"
                }
            }

            // Composer.
            Rectangle {
                Layout.fillWidth: true
                Layout.margins: 12
                Layout.preferredHeight: Math.min(Math.max(input.implicitHeight, 44), 220) + 12
                radius: theme.radius
                color: win.surface
                border.color: input.activeFocus ? Qt.darker(theme.accent, 1.3) : win.line

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 6

                    ScrollView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        TextArea {
                            id: input
                            focus: true
                            wrapMode: TextArea.Wrap
                            color: win.ink
                            font.pixelSize: 15
                            background: null
                            selectionColor: theme.accent
                            selectedTextColor: theme.accentForeground
                            Keys.onReturnPressed: (event) => {
                                if (event.modifiers & Qt.ShiftModifier)
                                    event.accepted = false
                                else
                                    win.submit()
                            }
                            Keys.onEnterPressed: (event) => win.submit()
                            Text {
                                x: input.leftPadding
                                y: input.topPadding
                                visible: input.text === "" && !input.preeditText
                                text: qsTr("Message the model")
                                color: win.dim
                                font: input.font
                                textFormat: Text.PlainText
                            }
                        }
                    }
                    Button {
                        Layout.alignment: Qt.AlignBottom
                        text: chat.busy ? qsTr("Stop") : qsTr("Send")
                        highlighted: !chat.busy
                        enabled: chat.busy || (input.text.trim() !== "" && chat.model !== "")
                        focusPolicy: Qt.NoFocus
                        onClicked: chat.busy ? chat.stop() : win.submit()
                    }
                }
            }

            // Counters: what the model is doing, the reply's tokens and
            // speed, and how full the context window is.
            Rectangle { Layout.fillWidth: true; height: 1; color: win.line }
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 14
                Layout.rightMargin: 14
                Layout.topMargin: 6
                Layout.bottomMargin: 6
                spacing: 16

                Text {
                    textFormat: Text.PlainText
                    color: chat.busy ? win.ink : win.dim
                    font.pixelSize: 12
                    text: chat.phase === "thinking" ? qsTr("Thinking…")
                        : chat.phase === "writing" ? qsTr("Writing…")
                        : chat.phase === "waiting" ? qsTr("Loading prompt…")
                        : qsTr("Ready")
                }
                Item { Layout.fillWidth: true }
                Text {
                    textFormat: Text.PlainText
                    color: win.dim
                    font.pixelSize: 12
                    visible: chat.replyTokens > 0
                    text: qsTr("%n tokens", "", chat.replyTokens)
                          + (chat.tokensPerSecond > 0 ? "  ·  " + qsTr("%1 tok/s").arg(chat.tokensPerSecond.toLocaleString(Qt.locale(), 'f', 1)) : "")
                }
                Text {
                    readonly property real ratio: chat.contextSize > 0 ? Math.min(1, chat.contextUsed / chat.contextSize) : 0
                    textFormat: Text.PlainText
                    font.pixelSize: 12
                    color: ratio > 0.85 ? "#f0b4b8" : win.dim
                    text: qsTr("Context %1 / %2").arg((chat.contextEstimated ? "~" : "") + win.num(chat.contextUsed))
                                                  .arg(chat.contextSize > 0 ? win.num(chat.contextSize) : "?")
                }
                Rectangle {
                    Layout.preferredWidth: 90
                    height: 4
                    radius: 2
                    color: win.line
                    Rectangle {
                        height: parent.height
                        radius: 2
                        width: parent.width * (chat.contextSize > 0 ? Math.min(1, chat.contextUsed / chat.contextSize) : 0)
                        color: width > parent.width * 0.85 ? "#e0707a" : theme.accent
                    }
                }
            }
        }

        // Every shortcut, on F1.
        Rectangle {
            anchors.fill: parent
            visible: win.helpVisible
            color: "#cc0e0e10"
            MouseArea { anchors.fill: parent; onClicked: win.helpVisible = false }
            Rectangle {
                anchors.centerIn: parent
                width: helpGrid.implicitWidth + 48
                height: helpGrid.implicitHeight + 48
                radius: theme.radius
                color: win.surface
                border.color: win.line
                Column {
                    id: helpGrid
                    anchors.centerIn: parent
                    spacing: 10
                    Repeater {
                        model: [
                            ["Enter", qsTr("Send")],
                            ["Shift+Enter", qsTr("New line")],
                            ["Esc", qsTr("Stop the reply")],
                            ["Ctrl+N", qsTr("New chat")],
                            ["Ctrl+T", qsTr("Thinking on or off")],
                            ["F1", qsTr("Show shortcuts")],
                            ["Ctrl+Q", qsTr("Quit")]
                        ]
                        delegate: Row {
                            required property var modelData
                            spacing: 24
                            Text {
                                width: 110
                                text: modelData[0]
                                color: theme.accent
                                font.family: "monospace"
                                textFormat: Text.PlainText
                            }
                            Text { text: modelData[1]; color: win.ink; textFormat: Text.PlainText }
                        }
                    }
                }
            }
        }
    }
}
