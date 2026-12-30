#pragma once

#include <QQuickItem>
#include <QImage>
#include <QMutex>
#include <QElapsedTimer>
#include <QStringList>
#include <atomic>
#include <thread>
#include <sys/types.h>

class MataCameraViewfinder : public QQuickItem {
    Q_OBJECT
    Q_PROPERTY(QString cameraLabel READ cameraLabel NOTIFY cameraChanged)
    Q_PROPERTY(int cameraCount READ cameraCount NOTIFY cameraChanged)
    Q_PROPERTY(bool isRear READ isRear NOTIFY cameraChanged)
    Q_PROPERTY(double fps READ fps NOTIFY fpsChanged)
    Q_PROPERTY(bool torchOn READ torchOn NOTIFY torchChanged)
    Q_PROPERTY(int focusValue READ focusValue WRITE setFocus NOTIFY focusChanged)
    Q_PROPERTY(bool running READ running NOTIFY runningChanged)

public:
    explicit MataCameraViewfinder(QQuickItem *parent = nullptr);
    ~MataCameraViewfinder() override;

    QString cameraLabel() const;
    int cameraCount() const { return m_cameraIds.size(); }
    bool isRear() const { return m_currentIdx < m_cameraMirrors.size() && !m_cameraMirrors[m_currentIdx]; }
    double fps() const { return m_fps; }
    bool torchOn() const { return m_torchOn; }
    int focusValue() const { return m_focusValue; }
    bool running() const { return m_running; }

    Q_INVOKABLE void start();
    Q_INVOKABLE void stop();
    Q_INVOKABLE void switchCamera();
    Q_INVOKABLE void toggleTorch();
    Q_INVOKABLE void setFocus(int val);
    Q_INVOKABLE QString capturePhoto();

signals:
    void cameraChanged();
    void fpsChanged();
    void torchChanged();
    void focusChanged();
    void runningChanged();
    void photoSaved(const QString &filePath);

protected:
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *) override;

private:
    void readerLoop(int pipeFd, int rot, bool mirror);
    void setTorchSysfs(bool on);
    QString findSubdevByName(const QString &targetName) const;

    QStringList m_cameraIds;
    QStringList m_cameraLabels;
    QStringList m_cameraFocusSubdevs;
    QList<int> m_cameraRotations;
    QList<bool> m_cameraMirrors;
    int m_currentIdx = 0;

    pid_t m_childPid = -1;
    int m_pipeFd = -1;
    std::atomic<bool> m_stopFlag{false};
    std::thread m_readerThread;

    QMutex m_frameMutex;
    QImage m_pendingFrame;
    bool m_frameDirty = false;
    QImage m_lastCaptureFrame;

    QElapsedTimer m_fpsTimer;
    int m_frameCounter = 0;
    double m_fps = 0.0;
    bool m_torchOn = false;
    int m_focusValue = 600;
    bool m_running = false;
};
