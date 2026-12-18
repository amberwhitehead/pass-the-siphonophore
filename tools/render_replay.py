#!/usr/bin/env python3
"""Render a Siphonophore puzzle JSONL replay into a bioluminescent timelapse MP4.

Usage:
    python3 tools/render_replay.py /data/replays/puzzle_0001.jsonl --out latest.mp4
"""
import argparse
import json
import math
import shutil
import subprocess
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont


WIDTH = 1280
HEIGHT = 720
BG_COLOR = (4, 18, 34)
WALL_FILL = (15, 42, 66)
WALL_RIM = (62, 168, 190)
GATE_FILL = (46, 84, 118)
GATE_RIM = (157, 107, 255)
PIECE_GRAND = (212, 123, 66)
PIECE_SUB = (60, 179, 166)
PIECE_CORE = (255, 207, 125)
GOAL_IDLE = (62, 232, 210)
GOAL_SOLVED = (255, 214, 107)
SURGE_COL = (48, 232, 224)
FLARE_COL = (255, 214, 102)
SIPHON_COL = (94, 255, 168)
SUN_COL = (124, 242, 232)
VENT_COL = (255, 174, 66)
TEXT_COL = (232, 250, 255)


def load_replay(path: Path):
    header = None
    frames = []
    footer = None
    with path.open("r", encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            obj = json.loads(line)
            kind = obj.get("type")
            if kind == "header":
                header = obj
            elif kind == "frame":
                frames.append(obj)
            elif kind == "end":
                footer = obj
    if header is None:
        raise ValueError(f"Replay {path} is missing a header line")
    return header, frames, footer


def make_projector(bounds):
    min_x, min_y = bounds[0]
    max_x, max_y = bounds[1]
    world_w = max_x - min_x
    world_h = max_y - min_y
    pad = 40.0
    scale = min((WIDTH - 2 * pad) / world_w, (HEIGHT - 2 * pad) / world_h)
    ox = (WIDTH - world_w * scale) * 0.5 - min_x * scale
    oy = (HEIGHT - world_h * scale) * 0.5 - min_y * scale

    def proj(x: float, y: float):
        return (x * scale + ox, y * scale + oy)

    return proj, scale


def draw_capsule(draw: ImageDraw.ImageDraw, ax, ay, bx, by, r, fill, rim):
    r_i = max(2, int(round(r)))
    draw.line([(ax, ay), (bx, by)], fill=fill, width=r_i * 2)
    draw.ellipse([ax - r, ay - r, ax + r, ay + r], fill=fill)
    draw.ellipse([bx - r, by - r, bx + r, by + r], fill=fill)
    dx, dy = bx - ax, by - ay
    length = math.hypot(dx, dy)
    if length > 0.5:
        nx, ny = -dy / length * r, dx / length * r
        draw.line([(ax + nx, ay + ny), (bx + nx, by + ny)], fill=rim, width=2)
        draw.line([(ax - nx, ay - ny), (bx - nx, by - ny)], fill=rim, width=2)


def draw_static_layer(header, proj, scale):
    img = Image.new("RGB", (WIDTH, HEIGHT), BG_COLOR)
    draw = ImageDraw.Draw(img, "RGBA")

    min_x, min_y = header["bounds"][0]
    max_x, max_y = header["bounds"][1]
    tl = proj(min_x, min_y)
    br = proj(max_x, max_y)
    draw.rectangle([tl[0], tl[1], br[0], br[1]], fill=(6, 24, 44, 255), outline=(36, 98, 122, 120), width=2)

    # Light sources (Sunlit Shallows & Abyssal Vents)
    for ls in header.get("light_sources", []):
        kind, lx, ly, lr = ls
        sx, sy = proj(lx, ly)
        rs = lr * scale
        col = SUN_COL if kind == "sunlight" else VENT_COL
        draw.ellipse([sx - rs, sy - rs, sx + rs, sy + rs], fill=(*col, 24), outline=(*col, 95), width=2)

    # Carved stone slots
    relics_by_id = {r["id"]: r for r in header.get("relics", [])}
    for sl in header.get("slots", []):
        rm = relics_by_id.get(sl["relic_id"])
        if not rm:
            continue
        sx0, sy0 = sl["pos"]
        ang = float(sl["angle"])
        ca, sa = math.cos(ang), math.sin(ang)
        cap_r = (float(rm["radius"]) + 6.0) * scale
        rim_col = (*GOAL_SOLVED, 180) if sl.get("is_grand") else (*GOAL_IDLE, 165)
        for ax, ay, bx, by in rm["capsules"]:
            p1 = proj(sx0 + ax * ca - ay * sa, sy0 + ax * sa + ay * ca)
            p2 = proj(sx0 + bx * ca - by * sa, sy0 + bx * sa + by * ca)
            draw_capsule(draw, p1[0], p1[1], p2[0], p2[1], cap_r, (4, 14, 26, 220), rim_col)

    # Permanent reef walls
    wr = float(header.get("wall_radius", 32.0)) * scale
    for w in header.get("walls", []):
        gate = w[4] if len(w) >= 5 else ""
        if gate:
            continue
        p1, p2 = proj(w[0], w[1]), proj(w[2], w[3])
        draw_capsule(draw, p1[0], p1[1], p2[0], p2[1], wr, WALL_FILL, WALL_RIM)

    return img


def role_color(role_int: int):
    if role_int == 1:
        return FLARE_COL
    if role_int == 2:
        return SIPHON_COL
    return SURGE_COL


def render_frame(base_img, header, frame, trails, proj, scale, font, solved_now: bool):
    img = base_img.copy()
    draw = ImageDraw.Draw(img, "RGBA")

    # Closed retractable gates
    open_gates = set(frame.get("open_gates", []))
    wr = float(header.get("wall_radius", 32.0)) * scale
    for w in header.get("walls", []):
        gate = w[4] if len(w) >= 5 else ""
        if gate and gate not in open_gates:
            p1, p2 = proj(w[0], w[1]), proj(w[2], w[3])
            draw_capsule(draw, p1[0], p1[1], p2[0], p2[1], wr, GATE_FILL, GATE_RIM)

    # Fading player trails
    for pid, pts in trails.items():
        if len(pts) < 2:
            continue
        for idx in range(1, len(pts)):
            x0, y0, role = pts[idx - 1]
            x1, y1, _ = pts[idx]
            alpha = int(120 * (idx / len(pts)))
            col = role_color(role)
            draw.line([proj(x0, y0), proj(x1, y1)], fill=(*col, alpha), width=2)

    # Multi-relics (or legacy single piece)
    relics_by_id = {r["id"]: r for r in header.get("relics", [])}
    if "relics" in frame:
        for r_item in frame["relics"]:
            rid, px, py, ang, locked = r_item
            rm = relics_by_id.get(rid)
            if not rm:
                continue
            ca, sa = math.cos(ang), math.sin(ang)
            cap_r = float(rm["radius"]) * scale
            fill = GOAL_SOLVED if locked else (PIECE_GRAND if rm.get("is_grand") else PIECE_SUB)
            for ax, ay, bx, by in rm["capsules"]:
                p1 = proj(px + ax * ca - ay * sa, py + ax * sa + ay * ca)
                p2 = proj(px + bx * ca - by * sa, py + bx * sa + by * ca)
                draw_capsule(draw, p1[0], p1[1], p2[0], p2[1], cap_r, (*fill, 232), (*PIECE_CORE, 200))
    elif "piece" in frame and "capsules" in header:
        px, py, ang, _pe = frame["piece"]
        ca, sa = math.cos(ang), math.sin(ang)
        cap_r = float(header.get("capsule_radius", 30.0)) * scale
        for ax, ay, bx, by in header["capsules"]:
            p1 = proj(px + ax * ca - ay * sa, py + ax * sa + ay * ca)
            p2 = proj(px + bx * ca - by * sa, py + bx * sa + by * ca)
            draw_capsule(draw, p1[0], p1[1], p2[0], p2[1], cap_r, (*PIECE_GRAND, 230), (*PIECE_CORE, 200))

    # Active players & pings
    for pl in frame.get("players", []):
        pid, x, y, role, glow, pinging = pl
        sx, sy = proj(x, y)
        col = role_color(role)
        r_body = max(3.5, (11.0 if role == 1 else 8.5) * scale * 2.5)
        if glow > 0.1 or pinging:
            r_glow = r_body * (3.0 if role == 1 else 2.2)
            draw.ellipse([sx - r_glow, sy - r_glow, sx + r_glow, sy + r_glow], fill=(*col, int(55 + 60 * glow)))
        if pinging:
            r_ring = r_body * (4.8 if role == 1 else 3.0)
            draw.ellipse([sx - r_ring, sy - r_ring, sx + r_ring, sy + r_ring], outline=(*col, 195), width=2)
        draw.ellipse([sx - r_body, sy - r_body, sx + r_body, sy + r_body], fill=(*col, 240))

    t = float(frame.get("t", 0.0))
    mins, secs = int(t) // 60, int(t) % 60
    pid = header.get("puzzle_id", 1)
    online = len(frame.get("players", []))
    label = f"SIPHONOPHORE  ·  PUZZLE #{pid}  ·  {online} SWIMMERS  ·  {mins:02d}:{secs:02d}"
    if solved_now:
        label += "  ·  SOLVED!"
    draw.rectangle([18, 14, 590, 44], fill=(4, 16, 28, 195), outline=(62, 168, 190, 90), width=1)
    draw.text((30, 22), label, fill=GOAL_SOLVED if solved_now else TEXT_COL, font=font)
    return img


def main():
    parser = argparse.ArgumentParser(description="Render a Siphonophore JSONL replay to MP4.")
    parser.add_argument("replay", type=Path, help="Input .jsonl replay path")
    parser.add_argument("--out", type=Path, required=True, help="Output .mp4 path")
    parser.add_argument("--fps", type=int, default=30, help="Output video FPS")
    parser.add_argument("--max-seconds", type=float, default=20.0, help="Target max timelapse length")
    args = parser.parse_args()

    header, frames, footer = load_replay(args.replay)
    if not frames:
        print("Replay contains no frames; skipping render.", file=sys.stderr)
        sys.exit(0)

    proj, scale = make_projector(header["bounds"])
    base_img = draw_static_layer(header, proj, scale)
    font = ImageFont.load_default()

    max_frames = max(1, int(args.fps * args.max_seconds))
    stride = max(1, math.ceil(len(frames) / max_frames))
    selected = frames[::stride]
    if selected[-1] is not frames[-1]:
        selected.append(frames[-1])

    solved = bool(footer and footer.get("solved", False))
    args.out.parent.mkdir(parents=True, exist_ok=True)

    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        trails = {}
        for fr in selected:
            for pid, x, y, role, _g, _p in fr.get("players", []):
                trails.setdefault(pid, []).append((x, y, role))
                if len(trails[pid]) > 24:
                    trails[pid].pop(0)
        png_out = args.out.with_suffix(".png")
        render_frame(base_img, header, selected[-1], trails, proj, scale, font, solved).save(png_out)
        print(f"ffmpeg not found; wrote summary frame to {png_out}")
        return

    cmd = [
        ffmpeg, "-y",
        "-f", "rawvideo", "-vcodec", "rawvideo", "-pix_fmt", "rgb24",
        "-s", f"{WIDTH}x{HEIGHT}", "-r", str(args.fps), "-i", "-",
        "-an", "-vcodec", "libx264", "-pix_fmt", "yuv420p", "-movflags", "+faststart",
        str(args.out),
    ]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stderr=subprocess.PIPE)
    trails = {}
    try:
        for idx, fr in enumerate(selected):
            for pid, x, y, role, _g, _p in fr.get("players", []):
                trails.setdefault(pid, []).append((x, y, role))
                if len(trails[pid]) > 24:
                    trails[pid].pop(0)
            is_last = idx == len(selected) - 1
            im = render_frame(base_img, header, fr, trails, proj, scale, font, solved and is_last)
            proc.stdin.write(im.tobytes())
        if selected:
            last_bytes = render_frame(base_img, header, selected[-1], trails, proj, scale, font, solved).tobytes()
            for _ in range(args.fps):
                proc.stdin.write(last_bytes)
        proc.stdin.close()
        stderr = proc.stderr.read().decode("utf-8", errors="replace")
        ret = proc.wait()
        if ret != 0:
            raise RuntimeError(f"ffmpeg failed ({ret}): {stderr}")
        print(f"Rendered {len(selected)} replay frames -> {args.out}")
    finally:
        if proc.poll() is None:
            proc.kill()


if __name__ == "__main__":
    main()
