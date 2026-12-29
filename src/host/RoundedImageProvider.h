// SPDX-License-Identifier: MIT
#pragma once

#include <QQuickImageProvider>

class RoundedImageProvider : public QQuickImageProvider {
public:
    RoundedImageProvider();
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;
};
