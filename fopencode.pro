QT += core gui network qml quick quickcontrols2

CONFIG += c++17 release
TARGET = fopencode
TEMPLATE = app

HEADERS += \
    src/chat.h \
    src/theme.h \
    src/translator.h

SOURCES += \
    src/main.cpp \
    src/chat.cpp \
    src/theme.cpp \
    src/translator.cpp

RESOURCES += src/resources.qrc
