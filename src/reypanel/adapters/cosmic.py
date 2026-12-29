# SPDX-License-Identifier: MIT
"""COSMIC compositor adapter (safe passive HDR/Night Shift + custom hook support)."""

from __future__ import annotations

from typing import Any

from .base import CompositorAdapter, MonitorInfo


class CosmicAdapter(CompositorAdapter):
    name = "cosmic"

    async def get_monitors(self) -> list[MonitorInfo]:
        return []

    async def set_hdr(self, output: str, enabled: bool) -> dict[str, Any]:
        # COSMIC Epoch 1 does not yet expose stable HDR toggle
        return {"ok": False, "hdr": False, "reason": "cosmic_hdr_unsupported"}
