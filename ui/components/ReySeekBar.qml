// SPDX-License-Identifier: MIT
import QtQuick
import ".."

// ReyPanel Signature Media Seek Bar
// Three bespoke, 2D-canvas styles built for dark glass Dynamic Island surfaces:
//   - "vernier" (default): Magnetic Acoustic Vernier skyline + dual-layer scrub preview + laser caliper
//   - "neon": Cathode neon filament + hollow cathode ring + synchronized micro-dash rail
//   - "glass": Refractive glass lens + traveling specular sheen + section diamond markers
Item {
    id: seekBar

    property real fraction: 0.0
    property bool playing: false
    property color accentColor: Theme.accent
    property color trackColor: "#26ffffff"
    property string styleMode: "vernier"
    property string trackSeed: ""
    property real durationUs: 0
    property bool compact: false

    // Internal animation & interaction state
    property real phase: 0.0
    property real energyLevel: playing ? 1.0 : 0.42
    property real hoverProgress: 0.0
    property real hoverX: -1
    property bool isHovering: false
    property bool isDragging: false
    property real dragFraction: 0.0
    property real dragVelocity: 0.0
    property real lastDragX: 0.0
    property real lastEmitMs: 0.0
    property var envelopeCache: []

    readonly property real displayFraction: isDragging ? dragFraction : Math.max(0, Math.min(1, fraction))
    readonly property real hoverFraction: {
        const pad = 8;
        const usable = Math.max(1, width - pad * 2);
        return Math.max(0, Math.min(1, (hoverX - pad) / usable));
    }

    signal seeked(real newFraction)

    implicitHeight: compact ? 22 : 28
    implicitWidth: 400

    function formatMicros(us) {
        const secs = Math.max(0, Math.floor((Number(us) || 0) / 1000000));
        const m = Math.floor(secs / 60);
        const s = secs % 60;
        return "%1:%2".arg(m).arg(s < 10 ? "0" + s : "" + s);
    }

    function rebuildEnvelope() {
        const seedText = String(trackSeed || "reypanel-default-track");
        let h = 2166136261;
        for (let i = 0; i < seedText.length; ++i) {
            h ^= seedText.charCodeAt(i);
            h = Math.imul(h, 16777619) >>> 0;
        }
        function nextRand() {
            h = (h + 0x6D2B79F5) >>> 0;
            let t = Math.imul(h ^ (h >>> 15), 1 | h);
            t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
            return ((t ^ (t >>> 14)) >>> 0) / 4294967296.0;
        }

        const count = 88;
        const out = [];
        const p1 = nextRand() * Math.PI * 2;
        const p2 = nextRand() * Math.PI * 2;
        const p3 = nextRand() * Math.PI * 2;

        for (let i = 0; i < count; ++i) {
            const u = i / (count - 1);
            // Musical macro-contour: intro swell -> verse/chorus arcs -> bridge -> outro taper
            const edgeTaper = Math.sin(Math.pow(u, 0.85) * Math.PI);
            const macro = 0.50
                + 0.24 * Math.sin(u * Math.PI * 3.2 + p1)
                + 0.16 * Math.cos(u * Math.PI * 7.5 + p2)
                + 0.10 * Math.sin(u * Math.PI * 15.0 + p3);
            const grain = 0.72 + nextRand() * 0.56;
            const val = Math.max(0.16, Math.min(1.0, (0.28 + 0.72 * edgeTaper) * macro * grain));
            out.push(val);
        }
        // Subtle 3-tap smoothing so silhouettes look organic & intentional
        const smoothed = [];
        for (let i = 0; i < count; ++i) {
            const a = out[Math.max(0, i - 1)];
            const b = out[i];
            const c = out[Math.min(count - 1, i + 1)];
            smoothed.push(Math.max(0.18, Math.min(1.0, a * 0.2 + b * 0.6 + c * 0.2)));
        }
        envelopeCache = smoothed;
        seekCanvas.requestPaint();
    }

    Component.onCompleted: rebuildEnvelope()
    onTrackSeedChanged: rebuildEnvelope()

    Behavior on energyLevel {
        NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
    }

    Behavior on hoverProgress {
        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
    }

    Behavior on dragVelocity {
        NumberAnimation { duration: 140; easing.type: Easing.OutQuad }
    }

    NumberAnimation on phase {
        from: 0.0
        to: Math.PI * 2
        duration: 2800
        loops: Animation.Infinite
        running: seekBar.playing && seekBar.visible
    }

    onPhaseChanged: seekCanvas.requestPaint()
    onFractionChanged: if (!isDragging) seekCanvas.requestPaint()
    onDragFractionChanged: seekCanvas.requestPaint()
    onEnergyLevelChanged: seekCanvas.requestPaint()
    onHoverProgressChanged: seekCanvas.requestPaint()
    onHoverXChanged: seekCanvas.requestPaint()
    onDragVelocityChanged: seekCanvas.requestPaint()
    onAccentColorChanged: seekCanvas.requestPaint()
    onStyleModeChanged: seekCanvas.requestPaint()
    onWidthChanged: seekCanvas.requestPaint()
    onHeightChanged: seekCanvas.requestPaint()

    Canvas {
        id: seekCanvas
        anchors.fill: parent
        antialiasing: true

        function rgbaStr(col, alpha) {
            const c = Qt.color(col);
            const r = Math.round(c.r * 255);
            const g = Math.round(c.g * 255);
            const b = Math.round(c.b * 255);
            return "rgba(" + r + "," + g + "," + b + "," + Math.max(0, Math.min(1, alpha)).toFixed(3) + ")";
        }

        function mixWhiteStr(col, whiteMix, alpha) {
            const c = Qt.color(col);
            const r = Math.round((c.r + (1 - c.r) * whiteMix) * 255);
            const g = Math.round((c.g + (1 - c.g) * whiteMix) * 255);
            const b = Math.round((c.b + (1 - c.b) * whiteMix) * 255);
            return "rgba(" + r + "," + g + "," + b + "," + Math.max(0, Math.min(1, alpha)).toFixed(3) + ")";
        }

        onPaint: {
            const ctx = getContext("2d");
            const w = width;
            const h = height;
            if (w <= 12 || h <= 6)
                return;

            ctx.clearRect(0, 0, w, h);

            const pad = 8;
            const usable = Math.max(1, w - pad * 2);
            const frac = seekBar.displayFraction;
            const splitX = pad + usable * frac;
            const midY = h * 0.5;
            const hp = seekBar.hoverProgress;
            const hx = seekBar.hoverX;
            const acc = seekBar.accentColor;
            const ph = seekBar.phase;
            const energy = seekBar.energyLevel;

            if (seekBar.styleMode === "neon") {
                paintNeon(ctx, w, h, pad, usable, splitX, midY, hp, hx, acc, ph, energy);
            } else if (seekBar.styleMode === "glass") {
                paintGlass(ctx, w, h, pad, usable, splitX, midY, hp, hx, acc, ph, energy);
            } else {
                paintVernier(ctx, w, h, pad, usable, splitX, midY, hp, hx, acc, ph, energy);
            }
        }

        // STYLE 1 (SIGNATURE DEFAULT): Magnetic Acoustic Vernier + Scrub Preview + Laser Caliper
        function paintVernier(ctx, w, h, pad, usable, splitX, midY, hp, hx, acc, ph, energy) {
            const env = seekBar.envelopeCache;
            const envLen = env ? env.length : 0;
            const step = seekBar.compact ? 5.0 : 5.4;
            const count = Math.max(20, Math.floor(usable / step));
            const barW = seekBar.compact ? 2.0 : 2.3;
            const maxHalfH = seekBar.compact ? (h * 0.36) : (h * 0.37);
            const minHalfH = 1.8;
            const actualStep = count > 1 ? (usable / (count - 1)) : usable;
            const sheenU = (ph / (Math.PI * 2));
            const sheenX = pad + (splitX - pad) * ((sheenU * 1.45) % 1.45 - 0.2);

            for (let i = 0; i < count; ++i) {
                const x = pad + i * actualStep;
                const u = count > 1 ? (i / (count - 1)) : 0;
                const envIdx = envLen > 0 ? Math.min(envLen - 1, Math.floor(u * envLen)) : 0;
                const baseAmp = envLen > 0 ? env[envIdx] : 0.5;
                const isMajor = (i % 8 === 0);

                // Acoustic playhead wave crest when playing
                const distHead = Math.abs(x - splitX);
                let liveMod = 0.0;
                if (energy > 0.45 && distHead < 46) {
                    const crest = Math.exp(-(distHead * distHead) / 480.0);
                    liveMod = crest * (0.28 + 0.22 * Math.sin(ph * 3.0 - i * 0.55)) * ((energy - 0.42) / 0.58);
                } else if (energy > 0.45 && x < splitX) {
                    liveMod = 0.06 * Math.sin(ph * 2.0 - i * 0.35) * ((energy - 0.42) / 0.58);
                }

                // Magnetic Gaussian proximity lift around hovered/dragged pointer
                let magBoost = 0.0;
                if (hp > 0.01 && hx >= 0) {
                    const dh = x - hx;
                    const g = Math.exp(-(dh * dh) / 680.0);
                    magBoost = g * hp;
                }

                const restScale = 0.56 + 0.44 * energy;
                const normH = Math.min(1.18, (baseAmp * restScale + (isMajor ? 0.08 : 0.0) + liveMod) * (1.0 + magBoost * 0.42));
                const halfH = Math.max(minHalfH, Math.min(h * 0.46, normH * maxHalfH));

                const isPlayed = x <= splitX + 0.5;
                const inForwardPreview = hp > 0.02 && hx > splitX && x > splitX && x <= hx;
                const inRewindPreview = hp > 0.02 && hx >= pad && hx < splitX && x >= hx && x <= splitX;

                let fillCol;
                if (isPlayed) {
                    // Traveling specular sheen across played capsules
                    let sheen = 0.0;
                    if (seekBar.playing && splitX > pad + 18) {
                        const ds = Math.abs(x - sheenX);
                        if (ds < 36)
                            sheen = Math.exp(-(ds * ds) / 260.0) * 0.48;
                    }
                    const headGlow = distHead < 20 ? (1.0 - distHead / 20.0) * 0.25 : 0.0;
                    const whiteMix = Math.min(0.82, sheen + headGlow + magBoost * 0.42);
                    const alpha = inRewindPreview ? (0.48 + 0.25 * (1.0 - hp)) : 0.96;
                    fillCol = mixWhiteStr(acc, whiteMix, alpha);
                } else if (inForwardPreview) {
                    fillCol = mixWhiteStr(acc, magBoost * 0.35, 0.26 + 0.34 * hp);
                } else {
                    const baseAlpha = isMajor ? 0.28 : 0.15;
                    fillCol = magBoost > 0.08
                        ? mixWhiteStr(acc, 0.55, baseAlpha + magBoost * 0.46)
                        : ("rgba(255,255,255," + baseAlpha.toFixed(2) + ")");
                }

                ctx.fillStyle = fillCol;
                ctx.beginPath();
                ctx.roundedRect(x - barW * 0.5, midY - halfH, barW, halfH * 2, barW * 0.5, barW * 0.5);
                ctx.fill();
            }

            // Subtle ghost cursor hairline on hover
            if (hp > 0.05 && !seekBar.isDragging && hx >= pad && hx <= w - pad) {
                ctx.strokeStyle = "rgba(255,255,255," + (0.28 * hp).toFixed(3) + ")";
                ctx.lineWidth = 1.0;
                ctx.beginPath();
                ctx.moveTo(hx, midY - h * 0.38);
                ctx.lineTo(hx, midY + h * 0.38);
                ctx.stroke();
            }

            // Signature ReyPanel Laser-Caliper Playhead (soft aura + white core + twin glowing crown beads)
            const caliperHalf = (seekBar.compact ? 8.5 : 10.5) + hp * 1.5;
            ctx.fillStyle = rgbaStr(acc, 0.24 + hp * 0.14);
            ctx.beginPath();
            ctx.roundedRect(splitX - 3.2, midY - caliperHalf - 1, 6.4, (caliperHalf + 1) * 2, 3.2, 3.2);
            ctx.fill();

            ctx.fillStyle = "#ffffff";
            ctx.beginPath();
            ctx.roundedRect(splitX - 1.1, midY - caliperHalf, 2.2, caliperHalf * 2, 1.1, 1.1);
            ctx.fill();

            // Top & bottom micro crown pearls
            const beadR = seekBar.isDragging ? 2.1 : (1.55 + hp * 0.35);
            ctx.fillStyle = mixWhiteStr(acc, 0.55, 0.98);
            ctx.beginPath();
            ctx.arc(splitX, midY - caliperHalf, beadR, 0, Math.PI * 2);
            ctx.arc(splitX, midY + caliperHalf, beadR, 0, Math.PI * 2);
            ctx.fill();
        }

        // STYLE 2: Cathode Neon Filament + Hollow Cathode Ring + Synchronized Micro-Dash Rail
        function paintNeon(ctx, w, h, pad, usable, splitX, midY, hp, hx, acc, ph, energy) {
            const lineY = midY - 3.0;
            const dashY = midY + 5.5;
            const ringR = (seekBar.compact ? 4.2 : 4.8) + hp * 1.4 + (seekBar.isDragging ? 0.8 : 0);

            // Recessed unplayed hairline
            ctx.strokeStyle = "rgba(255,255,255,0.14)";
            ctx.lineWidth = 2.0;
            ctx.lineCap = "round";
            ctx.beginPath();
            ctx.moveTo(pad, lineY);
            ctx.lineTo(w - pad, lineY);
            ctx.stroke();

            // Hover ghost fill
            if (hp > 0.02 && hx > splitX && hx <= w - pad) {
                ctx.strokeStyle = rgbaStr(acc, 0.32 * hp);
                ctx.lineWidth = 2.4;
                ctx.beginPath();
                ctx.moveTo(splitX + ringR, lineY);
                ctx.lineTo(hx, lineY);
                ctx.stroke();
            }

            // Played neon filament (outer halo + inner bloom + hot core)
            if (splitX > pad + 2) {
                const pulse = seekBar.playing ? (0.85 + 0.15 * Math.sin(ph * 2.0)) : 0.6;
                const endX = Math.max(pad, splitX - ringR + 1);

                ctx.strokeStyle = rgbaStr(acc, 0.16 * pulse * energy);
                ctx.lineWidth = 9.0;
                ctx.beginPath();
                ctx.moveTo(pad, lineY);
                ctx.lineTo(endX, lineY);
                ctx.stroke();

                ctx.strokeStyle = rgbaStr(acc, 0.42 * pulse);
                ctx.lineWidth = 4.6;
                ctx.beginPath();
                ctx.moveTo(pad, lineY);
                ctx.lineTo(endX, lineY);
                ctx.stroke();

                const grad = ctx.createLinearGradient(pad, lineY, splitX, lineY);
                grad.addColorStop(0.0, rgbaStr(acc, 0.85));
                grad.addColorStop(0.78, mixWhiteStr(acc, 0.25, 1.0));
                grad.addColorStop(1.0, mixWhiteStr(acc, 0.72, 1.0));
                ctx.strokeStyle = grad;
                ctx.lineWidth = 2.4;
                ctx.beginPath();
                ctx.moveTo(pad, lineY);
                ctx.lineTo(endX, lineY);
                ctx.stroke();
            }

            // Synchronized micro-dash rail underneath
            const dashCount = Math.max(18, Math.floor(usable / 11));
            const dashStep = dashCount > 1 ? (usable / (dashCount - 1)) : usable;
            const dashW = 4.2;
            const dashH = 2.0;
            for (let i = 0; i < dashCount; ++i) {
                const dx = pad + i * dashStep;
                const lit = dx <= splitX;
                const ghostLit = hp > 0.02 && hx > splitX && dx > splitX && dx <= hx;
                if (lit) {
                    const near = Math.abs(dx - splitX) < 22 ? 0.45 : 0.0;
                    ctx.fillStyle = mixWhiteStr(acc, near, 0.88);
                } else if (ghostLit) {
                    ctx.fillStyle = rgbaStr(acc, 0.35 * hp);
                } else {
                    ctx.fillStyle = "rgba(255,255,255,0.11)";
                }
                ctx.beginPath();
                ctx.roundedRect(dx - dashW * 0.5, dashY - dashH * 0.5, dashW, dashH, 1.0, 1.0);
                ctx.fill();
            }

            // Hollow Cathode Ring Playhead
            ctx.fillStyle = rgbaStr(acc, 0.24 + hp * 0.16);
            ctx.beginPath();
            ctx.arc(splitX, lineY, ringR + 3.2, 0, Math.PI * 2);
            ctx.fill();

            ctx.fillStyle = "#06070a";
            ctx.beginPath();
            ctx.arc(splitX, lineY, ringR, 0, Math.PI * 2);
            ctx.fill();

            ctx.strokeStyle = mixWhiteStr(acc, 0.65, 1.0);
            ctx.lineWidth = 1.9;
            ctx.beginPath();
            ctx.arc(splitX, lineY, ringR, 0, Math.PI * 2);
            ctx.stroke();

            // Tiny inner glowing filament dot
            ctx.fillStyle = "#ffffff";
            ctx.beginPath();
            ctx.arc(splitX, lineY, 1.35, 0, Math.PI * 2);
            ctx.fill();
        }

        // STYLE 3: Refractive Liquid-Glass Lens + Traveling Specular Sheen + Section Diamonds
        function paintGlass(ctx, w, h, pad, usable, splitX, midY, hp, hx, acc, ph, energy) {
            const trackH = seekBar.compact ? 4.4 : 5.4;
            const trackR = trackH * 0.5;

            // Frosted recessed track
            ctx.fillStyle = "rgba(255,255,255,0.11)";
            ctx.beginPath();
            ctx.roundedRect(pad, midY - trackR, usable, trackH, trackR, trackR);
            ctx.fill();

            // Subtle top specular hairline on channel
            ctx.strokeStyle = "rgba(255,255,255,0.10)";
            ctx.lineWidth = 0.8;
            ctx.beginPath();
            ctx.moveTo(pad + trackR, midY - trackR + 0.4);
            ctx.lineTo(w - pad - trackR, midY - trackR + 0.4);
            ctx.stroke();

            // Hover preview tint
            if (hp > 0.02 && hx > splitX && hx <= w - pad) {
                ctx.fillStyle = rgbaStr(acc, 0.28 * hp);
                ctx.beginPath();
                ctx.roundedRect(splitX, midY - trackR, hx - splitX, trackH, trackR, trackR);
                ctx.fill();
            }

            // Played luminous gradient ribbon + playback-gated specular sheen
            const fillW = Math.max(0, splitX - pad);
            if (fillW > 2) {
                const grad = ctx.createLinearGradient(pad, midY, splitX, midY);
                grad.addColorStop(0.0, rgbaStr(acc, 0.72));
                grad.addColorStop(0.7, rgbaStr(acc, 0.98));
                grad.addColorStop(1.0, mixWhiteStr(acc, 0.42, 1.0));
                ctx.fillStyle = grad;
                ctx.beginPath();
                ctx.roundedRect(pad, midY - trackR, fillW, trackH, trackR, trackR);
                ctx.fill();

                if (seekBar.playing && fillW > 24) {
                    const sheenPos = ((ph / (Math.PI * 2)) * 1.35 - 0.18);
                    const sx = pad + fillW * sheenPos;
                    const sw = Math.min(54, fillW * 0.4);
                    const sg = ctx.createLinearGradient(sx - sw, midY, sx + sw, midY);
                    sg.addColorStop(0.0, "rgba(255,255,255,0.0)");
                    sg.addColorStop(0.5, "rgba(255,255,255,0.48)");
                    sg.addColorStop(1.0, "rgba(255,255,255,0.0)");
                    ctx.save();
                    ctx.beginPath();
                    ctx.roundedRect(pad, midY - trackR, fillW, trackH, trackR, trackR);
                    ctx.clip();
                    ctx.fillStyle = sg;
                    ctx.fillRect(sx - sw, midY - trackR, sw * 2, trackH);
                    ctx.restore();
                }
            }

            // Delicate section diamond markers along upper rail (25%, 50%, 75%)
            const marks = [0.25, 0.50, 0.75];
            for (let m = 0; m < marks.length; ++m) {
                const mx = pad + usable * marks[m];
                const passed = mx <= splitX;
                const nearHover = hp > 0.05 && Math.abs(mx - hx) < 16;
                const dr = nearHover ? 3.2 : 2.1;
                const my = midY - trackR - 4.2;
                ctx.fillStyle = passed
                    ? mixWhiteStr(acc, nearHover ? 0.6 : 0.2, 0.92)
                    : (nearHover ? "rgba(255,255,255,0.85)" : "rgba(255,255,255,0.22)");
                ctx.beginPath();
                ctx.moveTo(mx, my - dr);
                ctx.lineTo(mx + dr, my);
                ctx.lineTo(mx, my + dr);
                ctx.lineTo(mx - dr, my);
                ctx.closePath();
                ctx.fill();
            }

            // Refractive Liquid-Glass Pill Lens Playhead (velocity squash-and-stretch!)
            const velStretch = Math.min(4.5, Math.abs(seekBar.dragVelocity) * 0.35);
            const pillW = (seekBar.compact ? 14.0 : 17.0) + hp * 3.0 + velStretch;
            const pillH = Math.max(7.0, (seekBar.compact ? 9.0 : 11.0) + hp * 1.4 - velStretch * 0.35);
            const pillR = pillH * 0.5;
            const px = splitX - pillW * 0.5;
            const py = midY - pillH * 0.5;

            // Soft refractive halo
            ctx.fillStyle = rgbaStr(acc, 0.22 + hp * 0.14);
            ctx.beginPath();
            ctx.roundedRect(px - 2, py - 2, pillW + 4, pillH + 4, pillR + 2, pillR + 2);
            ctx.fill();

            // Translucent dark-glass interior knockout
            ctx.fillStyle = "rgba(10,12,18,0.68)";
            ctx.beginPath();
            ctx.roundedRect(px, py, pillW, pillH, pillR, pillR);
            ctx.fill();

            // Crisp refractive specular glass rim
            ctx.strokeStyle = mixWhiteStr(acc, 0.78, 0.96);
            ctx.lineWidth = 1.45;
            ctx.beginPath();
            ctx.roundedRect(px, py, pillW, pillH, pillR, pillR);
            ctx.stroke();

            // Internal top specular glint arc
            ctx.strokeStyle = "rgba(255,255,255,0.62)";
            ctx.lineWidth = 1.0;
            ctx.beginPath();
            ctx.moveTo(px + pillR, py + 2.0);
            ctx.lineTo(px + pillW - pillR, py + 2.0);
            ctx.stroke();
        }
    }

    // Floating Frosted-Glass Scrub Timecode Pill (shown cleanly above cursor on hover/drag)
    Rectangle {
        id: timeTooltip
        visible: !seekBar.compact && seekBar.durationUs > 0 && opacity > 0.02
        opacity: (seekBar.isHovering || seekBar.isDragging) ? 1.0 : 0.0
        z: 5
        height: 19
        width: tipTxt.implicitWidth + 12
        radius: 9.5
        y: -height - 3
        x: {
            const rawX = (seekBar.isDragging ? (8 + Math.max(1, seekBar.width - 16) * seekBar.dragFraction) : seekBar.hoverX) - width * 0.5;
            return Math.max(2, Math.min(seekBar.width - width - 2, rawX));
        }
        color: "#f00b0d14"
        border.color: Theme.withAlpha(seekBar.accentColor, 0.55)
        border.width: 1

        Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        Text {
            id: tipTxt
            anchors.centerIn: parent
            text: seekBar.formatMicros(seekBar.durationUs * (seekBar.isDragging ? seekBar.dragFraction : seekBar.hoverFraction))
            color: "#ffffff"
            font.pixelSize: 10
            font.weight: Font.DemiBold
        }
    }

    MouseArea {
        id: scrubArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        preventStealing: true

        function fractionForX(mx) {
            const pad = 8;
            const usable = Math.max(1, width - pad * 2);
            return Math.max(0, Math.min(1, (mx - pad) / usable));
        }

        function emitSeek(f, force) {
            const now = Date.now();
            if (force || (now - seekBar.lastEmitMs) >= 85) {
                seekBar.lastEmitMs = now;
                seekBar.seeked(f);
            }
        }

        onEntered: {
            seekBar.isHovering = true;
            seekBar.hoverProgress = 1.0;
        }
        onExited: {
            seekBar.isHovering = false;
            if (!seekBar.isDragging)
                seekBar.hoverProgress = 0.0;
        }
        onPressed: (mouse) => {
            mouse.accepted = true;
            seekBar.isDragging = true;
            seekBar.hoverProgress = 1.0;
            seekBar.hoverX = mouse.x;
            seekBar.lastDragX = mouse.x;
            seekBar.dragVelocity = 0.0;
            const f = fractionForX(mouse.x);
            seekBar.dragFraction = f;
            emitSeek(f, true);
        }
        onPositionChanged: (mouse) => {
            seekBar.hoverX = mouse.x;
            if (pressed) {
                seekBar.dragVelocity = mouse.x - seekBar.lastDragX;
                seekBar.lastDragX = mouse.x;
                const f = fractionForX(mouse.x);
                seekBar.dragFraction = f;
                emitSeek(f, false);
            }
        }
        onReleased: (mouse) => {
            const f = fractionForX(mouse.x);
            seekBar.dragFraction = f;
            seekBar.isDragging = false;
            seekBar.dragVelocity = 0.0;
            if (!containsMouse)
                seekBar.hoverProgress = 0.0;
            emitSeek(f, true);
        }
        onCanceled: {
            seekBar.isDragging = false;
            seekBar.dragVelocity = 0.0;
            if (!containsMouse)
                seekBar.hoverProgress = 0.0;
        }
    }
}
