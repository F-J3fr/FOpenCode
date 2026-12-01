import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Window

ApplicationWindow {
    id: win
    // Open at a comfortable size, but never larger than the screen: a
    // window taller than the screen opens with its top out of reach.
    width: Math.min(820, Math.round(Screen.width * 0.9))
    height: Math.min(900, Math.round(Screen.height * 0.9))
    // Small enough to take the size a tiling or floating-workspace compositor
    // hands it on a small or scaled screen (Omarchy floats windows at 68% of
    // the screen height: 367px on a 1080p laptop at 2x). A larger minimum makes
    // the window outgrow the spot it was centred in, pushing its top, and the
    // titlebar used to drag it, off the screen.
    minimumWidth: 360
    minimumHeight: 300
    visible: true
    title: chat.model ? "FOpenCode · " + shortName(chat.model) : "FOpenCode"
    color: "#0e0e10"
    // One base size for controls and plain text; the rest is sized from it.
    font.pixelSize: 13

    Material.theme: Material.Dark
    Material.accent: theme.accent
    Material.roundedScale: theme.radius

    readonly property color surface: "#18181b"
    readonly property color line: "#2a2a2e"
    readonly property color ink: "#e7e7ea"
    readonly property color dim: "#8b8b93"
    property bool helpVisible: false
    readonly property real contextRatio: chat.contextSize > 0 ? Math.min(1, chat.contextUsed / chat.contextSize) : 0

    // Leaving an unsaved chat asks first: save it, delete it, or stay.
    property var pendingAction: null
    property var pendingCancel: null
    property bool quitting: false
    function guarded(action, cancel) {
        if (chat.unsaved) {
            pendingAction = action
            pendingCancel = cancel || null
            savePrompt.open()
        } else {
            action()
        }
    }
    function resolvePrompt(keep) {
        const action = pendingAction
        pendingAction = null
        pendingCancel = null
        savePrompt.close()
        if (keep && !chat.save())
            return
        if (action)
            action()
    }
    function newChat() { win.guarded(() => { chat.clear(); input.forceActiveFocus() }) }
    function quit() { win.guarded(() => { win.quitting = true; win.close() }) }
    onClosing: (close) => {
        if (!win.quitting && chat.unsaved) {
            close.accepted = false
            win.quit()
        }
    }
    Connections {
        target: chat
        function onTransferPrepared() {
            win.guarded(() => { chat.applyTransfer(); messages.stick = true; input.forceActiveFocus() },
                        () => chat.cancelTransfer())
        }
    }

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
    Shortcut { sequence: "Ctrl+Q"; context: Qt.ApplicationShortcut; onActivated: win.quit() }
    Shortcut { sequence: "Ctrl+N"; context: Qt.ApplicationShortcut; onActivated: win.newChat() }
    Shortcut { sequence: "Ctrl+S"; context: Qt.ApplicationShortcut; onActivated: chat.save() }
    Shortcut { sequence: "Ctrl+O"; context: Qt.ApplicationShortcut; onActivated: drawer.opened ? drawer.close() : drawer.open() }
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

            // Header: chats, model, thinking, save, new chat.
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                Layout.topMargin: 2
                Layout.bottomMargin: 2
                spacing: 4

                ToolButton {
                    text: qsTr("Chats")
                    focusPolicy: Qt.NoFocus
                    onClicked: drawer.open()
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Saved chats (Ctrl+O)")
                }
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
                    text: chat.saved ? qsTr("Saved") : qsTr("Save")
                    enabled: chat.unsaved
                    focusPolicy: Qt.NoFocus
                    onClicked: chat.save()
                    ToolTip.visible: hovered
                    ToolTip.text: chat.saved ? qsTr("Saved chats keep saving after every reply")
                                             : qsTr("Keep this chat (Ctrl+S)")
                }
                ToolButton {
                    text: qsTr("New chat")
                    focusPolicy: Qt.NoFocus
                    onClicked: win.newChat()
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
                    // The app's logo, drawn as a shape so it takes the theme's
                    // accent and needs no image plugin.
                    Shape {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 44
                        height: 44
                        opacity: 0.9
                        ShapePath {
                            scale: Qt.size(44 / 24, 44 / 24)
                            fillColor: theme.accent
                            fillRule: ShapePath.OddEvenFill
                            strokeWidth: 0
                            strokeColor: "transparent"
                            PathSvg {
                                path: "M6 3H18A4 4 0 0 1 22 7V14A4 4 0 0 1 18 18H11L6.5 22V18H6A4 4 0 0 1 2 14V7A4 4 0 0 1 6 3Z M6.4 8.3L7.8 6.9L11.4 10.5L7.8 14.1L6.4 12.7L8.6 10.5Z M12.6 12.1H17.6V14.1H12.6Z"
                            }
                        }
                    }
                    Item { width: 1; height: 4 }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: qsTr("Ask anything")
                        color: win.ink
                        font.pixelSize: 17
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
                        readonly property var segs: author === "user" || (author === "system" && !showThinking)
                                                    ? [] : win.segments(content)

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
                                font.pixelSize: 14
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

                            // A summary carried over from a longer chat,
                            // folded until clicked.
                            Text {
                                visible: row.author === "system"
                                text: (row.showThinking ? "▾ " : "▸ ") + qsTr("Carried over from the previous chat")
                                color: theme.accent
                                textFormat: Text.PlainText
                                font.pixelSize: 12
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: row.showThinking = !row.showThinking
                                }
                            }
                            Text {
                                visible: row.thinking !== ""
                                text: (row.showThinking ? "▾ " : "▸ ")
                                      + (row.streaming && row.content === "" ? qsTr("Thinking… · %n tokens", "", row.thinkingTokens)
                                                                             : qsTr("Thought · %n tokens", "", row.thinkingTokens))
                                color: win.dim
                                textFormat: Text.PlainText
                                font.pixelSize: 12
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
                                    font.pixelSize: 12
                                    leftPadding: 10
                                    Rectangle { width: 2; height: parent.height; color: win.line }
                                }
                            }
                            Text {
                                visible: row.streaming && row.content === "" && row.thinking === ""
                                text: "…"
                                color: win.dim
                                font.pixelSize: 14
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
                                    font.pixelSize: 14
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
                                        height: 26
                                        Text {
                                            Layout.leftMargin: 12
                                            text: panel.seg.lang || qsTr("code")
                                            color: win.dim
                                            font.pixelSize: 11
                                            textFormat: Text.PlainText
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            id: copyLabel
                                            Layout.rightMargin: 12
                                            property bool copied: false
                                            text: copied ? qsTr("Copied") : qsTr("Copy")
                                            color: copyArea.containsMouse ? win.ink : win.dim
                                            font.pixelSize: 11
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
                                            font.pixelSize: 12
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

            // Past 80% of the context, offer to carry on in a fresh chat
            // from a summary of this one.
            Rectangle {
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                Layout.topMargin: 8
                visible: chat.phase === "summarizing" || (win.contextRatio >= 0.8 && !chat.busy && messages.count > 0)
                height: transferRow.implicitHeight + 12
                radius: theme.radius
                color: win.surface
                border.color: win.line
                RowLayout {
                    id: transferRow
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 6
                    spacing: 10
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: win.ink
                        text: chat.phase === "summarizing"
                              ? qsTr("Summarizing this chat for a new one… %n tokens", "", chat.replyTokens)
                              : qsTr("The context is %1% full. Carry on in a new chat that starts from a summary of this one?")
                                    .arg(Math.round(win.contextRatio * 100))
                    }
                    FilledButton {
                        text: chat.phase === "summarizing" ? qsTr("Cancel") : qsTr("Transfer to new chat")
                        primary: chat.phase !== "summarizing"
                        focusPolicy: Qt.NoFocus
                        onClicked: chat.phase === "summarizing" ? chat.cancelTransfer() : chat.prepareTransfer()
                    }
                }
            }

            // Composer.
            Rectangle {
                Layout.fillWidth: true
                Layout.margins: 8
                Layout.preferredHeight: Math.min(Math.max(input.implicitHeight, 34), 200) + 8
                radius: theme.radius
                color: win.surface
                border.color: input.activeFocus ? Qt.darker(theme.accent, 1.3) : win.line

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 4
                    spacing: 4

                    ScrollView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        TextArea {
                            id: input
                            focus: true
                            wrapMode: TextArea.Wrap
                            color: win.ink
                            font.pixelSize: 14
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
                    FilledButton {
                        Layout.alignment: Qt.AlignBottom
                        text: chat.busy ? qsTr("Stop") : qsTr("Send")
                        primary: !chat.busy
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
                Layout.topMargin: 4
                Layout.bottomMargin: 4
                spacing: 12

                Text {
                    textFormat: Text.PlainText
                    color: chat.busy ? win.ink : win.dim
                    font.pixelSize: 11
                    text: chat.phase === "thinking" ? qsTr("Thinking…")
                        : chat.phase === "writing" ? qsTr("Writing…")
                        : chat.phase === "waiting" ? qsTr("Reading the prompt…")
                        : chat.phase === "summarizing" ? qsTr("Summarizing…")
                        : chat.loading ? qsTr("Loading model…")
                        : qsTr("Ready")
                }
                Item { Layout.fillWidth: true }
                Text {
                    textFormat: Text.PlainText
                    color: win.dim
                    font.pixelSize: 11
                    visible: chat.replyTokens > 0
                    text: qsTr("%n tokens", "", chat.replyTokens)
                          + (chat.tokensPerSecond > 0 ? "  ·  " + qsTr("%1 tok/s").arg(chat.tokensPerSecond.toLocaleString(Qt.locale(), 'f', 1)) : "")
                }
                Text {
                    visible: (chat.unsaved || chat.saved) && !chat.busy
                    text: qsTr("Transfer")
                    textFormat: Text.PlainText
                    font.pixelSize: 11
                    color: transferArea.containsMouse ? win.ink : theme.accent
                    MouseArea {
                        id: transferArea
                        anchors.fill: parent
                        anchors.margins: -6
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: chat.prepareTransfer()
                    }
                    ToolTip.visible: transferArea.containsMouse
                    ToolTip.text: qsTr("Start a new chat from a summary of this one, to free up context")
                }
                Text {
                    textFormat: Text.PlainText
                    font.pixelSize: 11
                    color: win.contextRatio > 0.85 ? "#f0b4b8" : win.dim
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

        // Saved chats, newest first. The list is only read from disk while
        // the drawer is open.
        Drawer {
            id: drawer
            objectName: "drawer"
            edge: Qt.LeftEdge
            width: Math.min(360, win.width * 0.85)
            height: win.height
            Overlay.modal: Rectangle { color: "#a0000000" }
            background: Rectangle { color: win.surface; Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: win.line } }

            ColumnLayout {
                anchors.fill: parent
                spacing: 0
                Text {
                    Layout.margins: 16
                    text: qsTr("Saved chats")
                    color: win.ink
                    font.pixelSize: 15
                    textFormat: Text.PlainText
                }
                Text {
                    Layout.leftMargin: 16
                    Layout.rightMargin: 16
                    Layout.fillWidth: true
                    visible: chatList.count === 0
                    text: qsTr("No saved chats yet. Save the one you're in with Ctrl+S.")
                    color: win.dim
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                }
                ListView {
                    id: chatList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: drawer.visible ? chat.history : []
                    ScrollBar.vertical: ScrollBar {}
                    delegate: Rectangle {
                        id: entry
                        required property var modelData
                        property bool confirming: false
                        width: ListView.view.width
                        height: 48
                        color: modelData.id === chat.chatId ? "#222226" : entryArea.containsMouse ? "#1e1e22" : "transparent"
                        MouseArea {
                            id: entryArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const id = entry.modelData.id
                                drawer.close()
                                if (id !== chat.chatId)
                                    win.guarded(() => { chat.open(id); messages.stick = true })
                            }
                            onExited: entry.confirming = false
                        }
                        Column {
                            anchors.left: parent.left
                            anchors.right: deleteLabel.left
                            anchors.leftMargin: 16
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 3
                            Text {
                                width: parent.width
                                text: entry.modelData.title
                                color: win.ink
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                            }
                            Text {
                                width: parent.width
                                text: entry.modelData.updated.toLocaleString(Qt.locale(), Locale.ShortFormat)
                                      + "  ·  " + win.shortName(entry.modelData.model)
                                color: win.dim
                                font.pixelSize: 10
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                            }
                        }
                        // Deleting takes a second click, so a slip can't lose a chat.
                        Text {
                            id: deleteLabel
                            anchors.right: parent.right
                            anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            visible: entryArea.containsMouse || entry.confirming
                            text: entry.confirming ? qsTr("Delete?") : "✕"
                            color: entry.confirming ? "#f0b4b8" : win.dim
                            textFormat: Text.PlainText
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -8
                                cursorShape: Qt.PointingHandCursor
                                onClicked: entry.confirming ? chat.remove(entry.modelData.id) : entry.confirming = true
                            }
                        }
                    }
                }
            }
        }

        // Asked before an unsaved chat would be left behind.
        Dialog {
            id: savePrompt
            anchors.centerIn: parent
            modal: true
            header: Text {
                text: qsTr("Save this chat?")
                color: win.ink
                font.pixelSize: 16
                padding: 24
                bottomPadding: 4
                textFormat: Text.PlainText
            }
            closePolicy: Popup.CloseOnEscape
            // Closed without a choice (Cancel or Esc): nothing is left behind.
            onClosed: {
                if (win.pendingAction && win.pendingCancel)
                    win.pendingCancel()
                win.pendingAction = null
                win.pendingCancel = null
            }
            Text {
                width: 320
                wrapMode: Text.Wrap
                text: qsTr("It isn't saved yet. Keep it in your chats, or delete it?")
                color: win.dim
                textFormat: Text.PlainText
            }
            Overlay.modal: Rectangle { color: "#a0000000" }
            // Material's own background is drawn with a shadow effect the
            // software renderer can't paint, so draw a plain one.
            background: Rectangle { color: win.surface; radius: theme.radius; border.color: win.line }
            // Delete stands apart from Save, so the destructive choice is
            // never the one under the thumb.
            footer: RowLayout {
                spacing: 4
                Button {
                    Layout.leftMargin: 16
                    Layout.bottomMargin: 8
                    text: qsTr("Delete")
                    flat: true
                    Material.foreground: "#f0b4b8"
                    onClicked: win.resolvePrompt(false)
                }
                Item { Layout.fillWidth: true }
                Button {
                    Layout.bottomMargin: 8
                    text: qsTr("Cancel")
                    flat: true
                    onClicked: savePrompt.close()
                }
                FilledButton {
                    Layout.rightMargin: 16
                    Layout.bottomMargin: 8
                    text: qsTr("Save")
                    onClicked: win.resolvePrompt(true)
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
                            ["Ctrl+S", qsTr("Save the chat")],
                            ["Ctrl+O", qsTr("Saved chats")],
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
