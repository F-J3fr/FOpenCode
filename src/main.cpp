// fopencode — a lightweight window for chatting with a local Ollama model.

#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QSettings>
#include <QUrl>

#include "chat.h"
#include "theme.h"
#include "translator.h"

int main(int argc, char *argv[]) {
    // Draw with the CPU's software renderer. The graphics card's memory and
    // time belong to the model; a text window never needs a GPU context.
    QQuickWindow::setGraphicsApi(QSGRendererInterface::Software);

    // Compact controls: Material's Dense variant is the desktop size, the
    // default one is sized for touch.
    if (!qEnvironmentVariableIsSet("QT_QUICK_CONTROLS_MATERIAL_VARIANT"))
        qputenv("QT_QUICK_CONTROLS_MATERIAL_VARIANT", "Dense");

    // zoom= in ~/.config/fopencode/fopencode.conf scales the whole window,
    // e.g. 0.9 for smaller or 1.2 for larger. It has to be set before the
    // application starts, so it applies at the next launch.
    {
        const double zoom = QSettings("fopencode", "fopencode").value("zoom", 1.0).toDouble();
        if (zoom >= 0.5 && zoom <= 3.0 && zoom != 1.0 && !qEnvironmentVariableIsSet("QT_SCALE_FACTOR"))
            qputenv("QT_SCALE_FACTOR", QByteArray::number(zoom));
    }

    QGuiApplication app(argc, argv);
    app.setApplicationName("fopencode");
    app.setOrganizationName("fopencode");
    app.setApplicationVersion("0.1.0");

    // Matches the window to fopencode.desktop, so the compositor (Wayland app_id)
    // and the launcher pick up the installed icon.
    app.setDesktopFileName("fopencode");
    app.setWindowIcon(QIcon::fromTheme("fopencode"));

    QQuickStyle::setStyle("Material");

    // Installed before anything is translated, and every qsTr() binding is
    // re-evaluated when the Omarchy language changes.
    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    const QString server = qEnvironmentVariable("OLLAMA_HOST", "127.0.0.1:11434");
    Chat chat(QUrl(server.startsWith("http") ? server : "http://" + server));
    if (argc > 1)
        chat.setModel(QString::fromLocal8Bit(argv[1]));

    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("chat", &chat);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;

    chat.refreshModels();
    const int status = app.exec();
    chat.release();
    return status;
}
