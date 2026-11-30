QT += core gui network quick quickcontrols2 testlib
CONFIG += c++17 testcase
TARGET = fopencode_tests
TEMPLATE = app

INCLUDEPATH += ../src

HEADERS += ../src/chat.h ../src/theme.h ../src/translator.h
SOURCES += fopencode_tests.cpp ../src/chat.cpp ../src/theme.cpp ../src/translator.cpp
