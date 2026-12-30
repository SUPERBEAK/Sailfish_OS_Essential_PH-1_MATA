#include <QGuiApplication>
#include <QQuickView>
#include <QtQml>
#include <sailfishapp.h>

#include "viewfinder.h"

int main(int argc, char *argv[])
{
    qmlRegisterType<MataCameraViewfinder>("MataCamera", 1, 0, "CameraViewfinder");

    QScopedPointer<QGuiApplication> app(SailfishApp::application(argc, argv));
    QScopedPointer<QQuickView> view(SailfishApp::createView());
    view->setSource(QUrl::fromLocalFile(QStringLiteral("/usr/share/mata-camera/qml/mata-camera.qml")));
    view->showFullScreen();
    return app->exec();
}
