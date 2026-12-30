#include "viewfinder.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QMetaObject>
#include <QQuickWindow>
#include <QSGSimpleTextureNode>
#include <QSGTexture>
#include <QTransform>

#include <cerrno>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <fcntl.h>
#include <linux/videodev2.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>

static constexpr int FRAME_W = 1280;
static constexpr int FRAME_H = 720;
static constexpr size_t FRAME_BYTES = FRAME_W * FRAME_H * 4;

MataCameraViewfinder::MataCameraViewfinder(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents, true);

    // Essential Phone PH-1 (essential-mata) cameras:
    //   0: Rear Color IMX258 (i2c-bus@1/camera@10, VCM ak7375 1-000f)
    //   1: Front IMX268      (i2c-bus@1/camera@1a)
    //   2: Rear Mono IMX258  (i2c-bus@0/camera@1a, VCM ak7375 0-000c)
    m_cameraIds << QStringLiteral("/base/soc@0/cci@ca0c000/i2c-bus@1/camera@10")
                << QStringLiteral("/base/soc@0/cci@ca0c000/i2c-bus@1/camera@1a")
                << QStringLiteral("/base/soc@0/cci@ca0c000/i2c-bus@0/camera@1a");
    m_cameraLabels << QStringLiteral("Rear")
                   << QStringLiteral("Front")
                   << QStringLiteral("Mono");
    m_cameraFocusSubdevs << QStringLiteral("ak7375 1-000f")
                         << QString()
                         << QStringLiteral("ak7375 0-000c");
    m_cameraRotations << 90 << 270 << 90;
    m_cameraMirrors << false << true << false;
}

MataCameraViewfinder::~MataCameraViewfinder()
{
    setTorchSysfs(false);
    stop();
}

QString MataCameraViewfinder::cameraLabel() const
{
    if (m_currentIdx >= 0 && m_currentIdx < m_cameraLabels.size())
        return m_cameraLabels[m_currentIdx];
    return QStringLiteral("Camera");
}

void MataCameraViewfinder::start()
{
    stop();

    int fds[2];
    if (pipe(fds) != 0) {
        fprintf(stderr, "[mata-camera] pipe() failed: %s\n", strerror(errno));
        return;
    }

    QByteArray camId = m_cameraIds[m_currentIdx].toUtf8();
    int rot = m_cameraRotations[m_currentIdx];
    bool mirror = m_cameraMirrors[m_currentIdx];

    pid_t pid = fork();
    if (pid < 0) {
        close(fds[0]);
        close(fds[1]);
        return;
    }

    if (pid == 0) {
        // Child process: runs libcamera with its OWN Adreno 540 GPU EGL context!
        close(fds[0]);
        dup2(fds[1], STDOUT_FILENO);
        close(fds[1]);

        int devnull = open("/dev/null", O_RDONLY);
        if (devnull >= 0) {
            dup2(devnull, STDIN_FILENO);
            close(devnull);
        }

        setenv("LIBCAMERA_SOFTISP_MODE", "gpu", 1);
        setenv("LIBCAMERA_LOG_LEVELS", "*:ERROR", 1);

        QByteArray camArg = "camera-name=" + camId;
        const char *argv[] = {
            "/usr/bin/gst-launch-1.0",
            "-q",
            "libcamerasrc",
            camArg.constData(),
            "!",
            "video/x-raw,width=1280,height=720",
            "!",
            "videoconvert",
            "!",
            "video/x-raw,format=RGBx",
            "!",
            "fdsink",
            "fd=1",
            "sync=false",
            nullptr
        };
        execv(argv[0], const_cast<char *const *>(argv));
        _exit(127);
    }

    // Parent process
    close(fds[1]);
    m_childPid = pid;
    m_pipeFd = fds[0];
    m_stopFlag.store(false);

    m_fpsTimer.start();
    m_frameCounter = 0;
    m_fps = 0.0;
    emit fpsChanged();

    m_readerThread = std::thread(&MataCameraViewfinder::readerLoop, this, m_pipeFd, rot, mirror);

    m_running = true;
    emit runningChanged();

    // Apply initial focus position on rear cameras
    if (isRear()) {
        setFocus(m_focusValue);
    }
}

void MataCameraViewfinder::stop()
{
    m_stopFlag.store(true);

    if (m_childPid > 0) {
        // Send SIGINT first so gst-launch-1.0 sends EOS / cleanly stops camss
        kill(m_childPid, SIGINT);
        int status = 0;
        bool exited = false;
        for (int i = 0; i < 20; ++i) {
            if (waitpid(m_childPid, &status, WNOHANG) == m_childPid) {
                exited = true;
                break;
            }
            usleep(25000); // 25ms * 20 = 500ms
        }
        if (!exited) {
            kill(m_childPid, SIGKILL);
            waitpid(m_childPid, &status, 0);
        }
        m_childPid = -1;
    }

    if (m_pipeFd >= 0) {
        close(m_pipeFd);
        m_pipeFd = -1;
    }

    if (m_readerThread.joinable()) {
        m_readerThread.join();
    }

    if (m_running) {
        m_running = false;
        emit runningChanged();
    }
}

void MataCameraViewfinder::switchCamera()
{
    if (m_cameraIds.size() <= 1) return;
    if (m_torchOn) toggleTorch();
    m_currentIdx = (m_currentIdx + 1) % m_cameraIds.size();
    emit cameraChanged();
    start();
}

void MataCameraViewfinder::readerLoop(int pipeFd, int rot, bool mirror)
{
    std::vector<uint8_t> buf(FRAME_BYTES);
    QTransform xf;
    if (rot != 0) xf.rotate(rot);

    while (!m_stopFlag.load()) {
        size_t got = 0;
        while (got < FRAME_BYTES && !m_stopFlag.load()) {
            ssize_t n = read(pipeFd, buf.data() + got, FRAME_BYTES - got);
            if (n > 0) {
                got += static_cast<size_t>(n);
            } else if (n < 0 && errno == EINTR) {
                continue;
            } else {
                // EOF or pipe closed
                return;
            }
        }
        if (m_stopFlag.load() || got < FRAME_BYTES) break;

        QImage raw(buf.data(), FRAME_W, FRAME_H, FRAME_W * 4, QImage::Format_RGBX8888);
        QImage oriented = raw.transformed(xf, Qt::FastTransformation);
        if (mirror) oriented = oriented.mirrored(true, false);

        {
            QMutexLocker lock(&m_frameMutex);
            m_pendingFrame = oriented;
            m_lastCaptureFrame = oriented;
            m_frameDirty = true;
        }

        m_frameCounter++;
        qint64 elapsed = m_fpsTimer.elapsed();
        if (elapsed >= 1000) {
            m_fps = (m_frameCounter * 1000.0) / elapsed;
            m_frameCounter = 0;
            m_fpsTimer.restart();
            QMetaObject::invokeMethod(this, "fpsChanged", Qt::QueuedConnection);
        }

        QMetaObject::invokeMethod(this, "update", Qt::QueuedConnection);
    }
}

QSGNode *MataCameraViewfinder::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *)
{
    auto *node = static_cast<QSGSimpleTextureNode *>(oldNode);
    QImage frame;
    bool dirty = false;

    {
        QMutexLocker lock(&m_frameMutex);
        if (m_frameDirty && !m_pendingFrame.isNull()) {
            frame = m_pendingFrame;
            m_frameDirty = false;
            dirty = true;
        }
    }

    if (!node) {
        if (frame.isNull()) return nullptr;
        node = new QSGSimpleTextureNode();
        node->setOwnsTexture(true);
        node->setFiltering(QSGTexture::Linear);
    }

    if (dirty && window()) {
        QSGTexture *tex = window()->createTextureFromImage(
            frame.convertToFormat(QImage::Format_ARGB32_Premultiplied));
        node->setTexture(tex);
    }

    if (node->texture()) {
        QSizeF texSize = node->texture()->textureSize();
        QRectF bounds = boundingRect();
        if (texSize.width() > 0 && texSize.height() > 0 && bounds.width() > 0 && bounds.height() > 0) {
            qreal scale = qMin(bounds.width() / texSize.width(), bounds.height() / texSize.height());
            qreal dw = texSize.width() * scale;
            qreal dh = texSize.height() * scale;
            qreal dx = (bounds.width() - dw) * 0.5;
            qreal dy = (bounds.height() - dh) * 0.5;
            node->setRect(QRectF(dx, dy, dw, dh));
        } else {
            node->setRect(bounds);
        }
    }
    return node;
}

QString MataCameraViewfinder::findSubdevByName(const QString &targetName) const
{
    if (targetName.isEmpty()) return QString();
    QDir dir(QStringLiteral("/sys/class/video4linux"));
    for (const QString &entry : dir.entryList(QStringList() << QStringLiteral("v4l-subdev*"), QDir::Dirs)) {
        QFile f(dir.filePath(entry + QStringLiteral("/name")));
        if (f.open(QIODevice::ReadOnly)) {
            QString name = QString::fromUtf8(f.readAll()).trimmed();
            if (name == targetName) {
                return QStringLiteral("/dev/") + entry;
            }
        }
    }
    return QString();
}

void MataCameraViewfinder::setFocus(int val)
{
    val = qBound(0, val, 4095);
    m_focusValue = val;
    emit focusChanged();

    if (m_currentIdx >= m_cameraFocusSubdevs.size()) return;
    QString devPath = findSubdevByName(m_cameraFocusSubdevs[m_currentIdx]);
    if (devPath.isEmpty()) return;

    int fd = open(devPath.toUtf8().constData(), O_RDWR);
    if (fd >= 0) {
        struct v4l2_control ctrl = {};
        ctrl.id = V4L2_CID_FOCUS_ABSOLUTE;
        ctrl.value = val;
        ioctl(fd, VIDIOC_S_CTRL, &ctrl);
        close(fd);
    }
}

void MataCameraViewfinder::setTorchSysfs(bool on)
{
    // Use Essential PH-1's WHITE flash LED (not yellow)
    QFile f(QStringLiteral("/sys/class/leds/white:flash/brightness"));
    if (f.open(QIODevice::WriteOnly)) {
        f.write(on ? "128\n" : "0\n");
        f.close();
    }
}

void MataCameraViewfinder::toggleTorch()
{
    m_torchOn = !m_torchOn;
    setTorchSysfs(m_torchOn);
    emit torchChanged();
}

QString MataCameraViewfinder::capturePhoto()
{
    QImage img;
    {
        QMutexLocker lock(&m_frameMutex);
        img = m_lastCaptureFrame;
    }
    if (img.isNull()) return QString();

    QString dirPath = QDir::homePath() + QStringLiteral("/Pictures/Camera");
    QDir().mkpath(dirPath);
    QString fname = QStringLiteral("IMG_%1.jpg")
        .arg(QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd_HHmmss")));
    QString fullPath = dirPath + QLatin1Char('/') + fname;
    if (img.save(fullPath, "JPEG", 92)) {
        emit photoSaved(fullPath);
        return fullPath;
    }
    return QString();
}
