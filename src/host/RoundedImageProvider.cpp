// SPDX-License-Identifier: MIT
#include "RoundedImageProvider.h"

#include <QFileInfo>
#include <QImageReader>
#include <QPainter>
#include <QPainterPath>
#include <QUrl>
#include <algorithm>

RoundedImageProvider::RoundedImageProvider()
    : QQuickImageProvider(QQuickImageProvider::Image)
{
}

QImage RoundedImageProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    // Format: "<radiusPx>/<percent-encoded file:// or local path>"
    const int slash = id.indexOf(QLatin1Char('/'));
    if (slash <= 0 || slash + 1 >= id.size()) {
        return QImage();
    }

    const qreal radiusRaw = id.left(slash).toDouble();
    const QString decoded = QUrl::fromPercentEncoding(id.mid(slash + 1).toUtf8()).trimmed();
    if (decoded.isEmpty()) {
        return QImage();
    }

    QString localPath = decoded;
    if (decoded.startsWith(QStringLiteral("file://"))) {
        localPath = QUrl(decoded).toLocalFile();
    }
    if (localPath.isEmpty() || !QFileInfo::exists(localPath)) {
        return QImage();
    }

    const int targetW = requestedSize.width() > 0 ? std::min(requestedSize.width(), 512) : 128;
    const int targetH = requestedSize.height() > 0 ? std::min(requestedSize.height(), 512) : targetW;

    QImageReader reader(localPath);
    reader.setAutoTransform(true);
    const QSize orig = reader.size();
    if (orig.isValid() && orig.width() > 0 && orig.height() > 0) {
        // Pre-scale during decode (aspect-fill) so huge 3000x3000 album covers never decode full RGBA into RAM!
        const QSize scaled = orig.scaled(targetW, targetH, Qt::KeepAspectRatioByExpanding);
        if (scaled.width() < orig.width() && scaled.height() < orig.height()) {
            reader.setScaledSize(scaled);
        }
    }

    QImage src = reader.read();
    if (src.isNull()) {
        return QImage();
    }

    if (src.width() != targetW || src.height() != targetH) {
        src = src.scaled(targetW, targetH, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
    }
    const int cx = std::max(0, (src.width() - targetW) / 2);
    const int cy = std::max(0, (src.height() - targetH) / 2);
    const QImage cropped = src.copy(cx, cy, std::min(targetW, src.width()), std::min(targetH, src.height()));

    QImage out(targetW, targetH, QImage::Format_ARGB32_Premultiplied);
    out.fill(Qt::transparent);

    QPainter painter(&out);
    painter.setRenderHint(QPainter::Antialiasing, true);
    painter.setRenderHint(QPainter::SmoothPixmapTransform, true);

    // Radius is specified in logical pixels; scale proportionally if HiDPI requestedSize > logical
    const qreal clampedR = std::clamp(radiusRaw, 0.0, std::min(targetW, targetH) * 0.5);
    QPainterPath clipPath;
    clipPath.addRoundedRect(QRectF(0.0, 0.0, targetW, targetH), clampedR, clampedR);
    painter.setClipPath(clipPath);
    painter.drawImage(QRect(0, 0, targetW, targetH), cropped);
    painter.end();

    if (size) {
        *size = out.size();
    }
    return out;
}
