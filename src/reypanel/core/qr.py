# SPDX-License-Identifier: MIT
"""Zero-dependency pure-Python QR Code encoder (ISO/IEC 18004 Byte Mode, Versions 1-6, ECC Level L)."""

from __future__ import annotations

# (version, total_codewords, ec_codewords_per_block, num_blocks, data_codewords_capacity, alignment_centers)
_VERSION_SPECS: list[tuple[int, int, int, int, int, list[int]]] = [
    (1, 26, 7, 1, 19, []),
    (2, 44, 10, 1, 34, [6, 18]),
    (3, 70, 15, 1, 55, [6, 22]),
    (4, 100, 20, 1, 80, [6, 26]),
    (5, 134, 26, 1, 108, [6, 30]),
    (6, 172, 18, 2, 136, [6, 34]),
]

# Precompute GF(256) exp/log tables with primitive polynomial x^8 + x^4 + x^3 + x^2 + 1 (0x11d)
_GF_EXP = [0] * 512
_GF_LOG = [0] * 256
_x = 1
for _i in range(255):
    _GF_EXP[_i] = _x
    _GF_LOG[_x] = _i
    _x <<= 1
    if _x & 0x100:
        _x ^= 0x11D
for _i in range(255, 512):
    _GF_EXP[_i] = _GF_EXP[_i - 255]


def _gf_mul(a: int, b: int) -> int:
    if a == 0 or b == 0:
        return 0
    return _GF_EXP[_GF_LOG[a] + _GF_LOG[b]]


def _rs_generator(degree: int) -> list[int]:
    poly = [1]
    for i in range(degree):
        root = _GF_EXP[i]
        nxt = [0] * (len(poly) + 1)
        for j, coef in enumerate(poly):
            nxt[j] ^= coef
            nxt[j + 1] ^= _gf_mul(coef, root)
        poly = nxt
    return poly


def _rs_encode(data: list[int], ec_len: int) -> list[int]:
    gen = _rs_generator(ec_len)
    rem = list(data) + [0] * ec_len
    for i in range(len(data)):
        coef = rem[i]
        if coef != 0:
            for j in range(1, len(gen)):
                rem[i + j] ^= _gf_mul(gen[j], coef)
    return rem[len(data) :]


def _format_bits(mask_id: int) -> int:
    # ECC Level L = 01 (2 bits) + mask_id (3 bits) -> 5-bit data
    data = (0b01 << 3) | (mask_id & 0b111)
    rem = data << 10
    gen = 0b10100110111
    for i in range(14, 9, -1):
        if rem & (1 << i):
            rem ^= gen << (i - 10)
    return ((data << 10) | rem) ^ 0b101010000010010


def _mask_fn(mask_id: int, r: int, c: int) -> bool:
    if mask_id == 0:
        return (r + c) % 2 == 0
    if mask_id == 1:
        return r % 2 == 0
    if mask_id == 2:
        return c % 3 == 0
    if mask_id == 3:
        return (r + c) % 3 == 0
    if mask_id == 4:
        return ((r // 2) + (c // 3)) % 2 == 0
    if mask_id == 5:
        return ((r * c) % 2) + ((r * c) % 3) == 0
    if mask_id == 6:
        return (((r * c) % 2) + ((r * c) % 3)) % 2 == 0
    return (((r + c) % 2) + ((r * c) % 3)) % 2 == 0


def _penalty(grid: list[list[bool]]) -> int:
    n = len(grid)
    score = 0
    # Rule 1: runs of >= 5
    for r in range(n):
        run_c = 1
        for c in range(1, n):
            if grid[r][c] == grid[r][c - 1]:
                run_c += 1
            else:
                if run_c >= 5:
                    score += 3 + (run_c - 5)
                run_c = 1
        if run_c >= 5:
            score += 3 + (run_c - 5)
    for c in range(n):
        run_r = 1
        for r in range(1, n):
            if grid[r][c] == grid[r - 1][c]:
                run_r += 1
            else:
                if run_r >= 5:
                    score += 3 + (run_r - 5)
                run_r = 1
        if run_r >= 5:
            score += 3 + (run_r - 5)
    # Rule 2: 2x2 blocks
    for r in range(n - 1):
        for c in range(n - 1):
            v = grid[r][c]
            if v == grid[r][c + 1] == grid[r + 1][c] == grid[r + 1][c + 1]:
                score += 3
    # Rule 4: dark/light balance
    dark = sum(1 for row in grid for v in row if v)
    pct = (dark * 100) / (n * n)
    score += int(abs(pct - 50) // 5) * 10
    return score


def escape_wifi_qr(value: str) -> str:
    """Escape special characters for standard WIFI: QR payload."""
    out = []
    for ch in value:
        if ch in ("\\", ";", ",", ":", '"'):
            out.append("\\" + ch)
        else:
            out.append(ch)
    return "".join(out)


def encode_qr_matrix(text: str) -> list[list[bool]]:
    """Encode UTF-8 text into a scannable QR boolean matrix (True = dark module)."""
    payload = text.encode("utf-8")
    spec = None
    for s in _VERSION_SPECS:
        # 4-bit mode + 8-bit length + payload bytes + 4-bit terminator -> fits if len(payload) + 2 <= data_cap
        if len(payload) + 2 <= s[4]:
            spec = s
            break
    if spec is None:
        # Truncate safely only for extremely long payloads (>134 bytes)
        spec = _VERSION_SPECS[-1]
        payload = payload[: spec[4] - 2]

    version, _total_cw, ec_per_block, num_blocks, data_cap, align = spec
    size = 17 + version * 4

    # 1. Build bit stream: Byte Mode (0100) + 8-bit length + bytes + terminator + pad
    bits: list[int] = []

    def push_bits(val: int, width: int) -> None:
        for shift in range(width - 1, -1, -1):
            bits.append((val >> shift) & 1)

    push_bits(0b0100, 4)
    push_bits(len(payload), 8)
    for b in payload:
        push_bits(b, 8)
    cap_bits = data_cap * 8
    term = min(4, cap_bits - len(bits))
    push_bits(0, term)
    while len(bits) % 8 != 0:
        bits.append(0)

    data_bytes = [0] * (len(bits) // 8)
    for i in range(len(data_bytes)):
        v = 0
        for b in range(8):
            v = (v << 1) | bits[i * 8 + b]
        data_bytes[i] = v

    pad_cycle = (0xEC, 0x11)
    p_idx = 0
    while len(data_bytes) < data_cap:
        data_bytes.append(pad_cycle[p_idx % 2])
        p_idx += 1

    # 2. Split into blocks and compute Reed-Solomon ECC codewords
    block_size = data_cap // num_blocks
    data_blocks: list[list[int]] = []
    ec_blocks: list[list[int]] = []
    for b in range(num_blocks):
        chunk = data_bytes[b * block_size : (b + 1) * block_size]
        data_blocks.append(chunk)
        ec_blocks.append(_rs_encode(chunk, ec_per_block))

    # Interleave codewords
    codewords: list[int] = []
    for i in range(block_size):
        for blk in data_blocks:
            codewords.append(blk[i])
    for i in range(ec_per_block):
        for ec in ec_blocks:
            codewords.append(ec[i])

    # 3. Place function patterns (finder, separator, timing, alignment, dark module, format reserve)
    grid: list[list[bool]] = [[False] * size for _ in range(size)]
    is_func: list[list[bool]] = [[False] * size for _ in range(size)]

    def set_func(r: int, c: int, val: bool) -> None:
        if 0 <= r < size and 0 <= c < size:
            grid[r][c] = val
            is_func[r][c] = True

    def place_finder(top: int, left: int) -> None:
        for dr in range(-1, 8):
            for dc in range(-1, 8):
                r, c = top + dr, left + dc
                if 0 <= r < size and 0 <= c < size:
                    in_outer = 0 <= dr <= 6 and 0 <= dc <= 6
                    on_border = dr in (0, 6) or dc in (0, 6)
                    in_core = 2 <= dr <= 4 and 2 <= dc <= 4
                    set_func(r, c, in_outer and (on_border or in_core))

    place_finder(0, 0)
    place_finder(0, size - 7)
    place_finder(size - 7, 0)

    # Timing patterns
    for i in range(8, size - 8):
        set_func(6, i, i % 2 == 0)
        set_func(i, 6, i % 2 == 0)

    # Alignment patterns
    for ar in align:
        for ac in align:
            if is_func[ar][ac]:
                continue
            for dr in range(-2, 3):
                for dc in range(-2, 3):
                    val = max(abs(dr), abs(dc)) != 1
                    set_func(ar + dr, ac + dc, val)

    # Reserve format info strips & dark module
    for i in range(9):
        if i != 6:
            set_func(8, i, False)
            set_func(i, 8, False)
    for i in range(8):
        set_func(8, size - 1 - i, False)
        set_func(size - 1 - i, 8, False)
    set_func(4 * version + 9, 8, True)

    # 4. Place data bits in zigzag columns
    cw_bits: list[int] = []
    for cw in codewords:
        for shift in range(7, -1, -1):
            cw_bits.append((cw >> shift) & 1)

    bit_idx = 0
    upward = True
    col = size - 1
    while col > 0:
        if col == 6:
            col -= 1
        rows = range(size - 1, -1, -1) if upward else range(size)
        for r in rows:
            for dc in (0, -1):
                c = col + dc
                if not is_func[r][c]:
                    grid[r][c] = bool(cw_bits[bit_idx]) if bit_idx < len(cw_bits) else False
                    bit_idx += 1
        upward = not upward
        col -= 2

    # 5. Evaluate all 8 masks and choose minimum penalty
    best_grid: list[list[bool]] | None = None
    best_score = 10**9

    for mask_id in range(8):
        cand = [row[:] for row in grid]
        for r in range(size):
            for c in range(size):
                if not is_func[r][c] and _mask_fn(mask_id, r, c):
                    cand[r][c] = not cand[r][c]

        fmt = _format_bits(mask_id)
        # Write format bits around top-left and split bottom-left / top-right
        for i in range(6):
            cand[8][i] = bool((fmt >> (14 - i)) & 1)
        cand[8][7] = bool((fmt >> 8) & 1)
        cand[8][8] = bool((fmt >> 7) & 1)
        cand[7][8] = bool((fmt >> 6) & 1)
        for i in range(6):
            cand[5 - i][8] = bool((fmt >> (5 - i)) & 1)

        for i in range(8):
            cand[8][size - 1 - i] = bool((fmt >> i) & 1)
        for i in range(7):
            cand[size - 1 - i][8] = bool((fmt >> (14 - i)) & 1)

        sc = _penalty(cand)
        if sc < best_score:
            best_score = sc
            best_grid = cand

    assert best_grid is not None
    return best_grid
