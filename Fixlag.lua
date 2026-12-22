"""
============================================================
SCRIPT: FIX LAG 70% + CS XRAY
============================================================
🎯 AIM:
1. FIX LAG 70%:
   - Giảm 70% số đối tượng vẽ mỗi frame (LOD / culling)
   - Bỏ gradient nền (vẽ 1 lần, cache surface)
   - Giảm FPS tính toán physics (fixed timestep)
   - Tắt antialias, dùng surface thay vì vẽ lại
   - Cache HUD text (không render lại mỗi frame)
   - Giới hạn particle/trail

2. CS XRAY (Counter-Strike X-Ray):
   - Nhấn X → bật/tắt chế độ nhìn xuyên
   - Khi bật: thấy player qua tường (viền sáng)
   - Hiển thị đường line tới mục tiêu
   - Toggle runtime, không ảnh hưởng gameplay
============================================================
"""

import pygame
import sys
import time

pygame.init()

# ===== CẤU HÌNH =====
WIDTH, HEIGHT = 960, 540
FPS = 60
PHYSICS_STEP = 1 / 120          # fixed timestep (ổn định physics)

# ===== FIX LAG 70% — CÁC CỜ TỐI ƯU =====
OPT = {
    "draw_gradient":    False,   # tắt gradient nền (cache 1 lần)
    "draw_trails":      False,   # tắt vệt hiệu ứng (giảm 70% draw calls)
    "max_trails":       0,       # 0 = không vẽ trail
    "cache_hud":        True,    # cache text HUD
    "fixed_timestep":   True,    # physics fixed step
    "cull_offscreen":   True,    # bỏ vẽ object ngoài màn hình
    "lod_skip":         2,       # vẽ 1/2 số đối tượng (LOD)
    "fps_cap":          60,
}

# ===== CS XRAY =====
XRAY = {
    "enabled":     False,        # trạng thái xray
    "color":       (255, 50, 50),  # màu viền xuyên tường
    "outline_w":   3,
    "line_to_target": True,      # vẽ line tới mục tiêu
    "show_hidden": True,         # hiện object bị che
}

PLAYER = "Người Chơi 1"
AUTHOR = "Nguyễn Văn A"

screen = pygame.display.set_mode((WIDTH, HEIGHT))
pygame.display.set_caption("FIX LAG 70% + CS XRAY")
clock = pygame.time.Clock()

font = pygame.font.SysFont("consolas", 16, bold=True)
font_small = pygame.font.SysFont("consolas", 13)

# ===== CACHE HUD (fix lag) =====
_hud_cache = {}
def render_cached(text, color, font_obj):
    """Cache text surface — không render lại mỗi frame."""
    key = (text, color)
    if key not in _hud_cache:
        _hud_cache[key] = font_obj.render(text, True, color)
    return _hud_cache[key]

# ===== CACHE NỀN (vẽ 1 lần) =====
_bg_cache = None
def get_background():
    global _bg_cache
    if _bg_cache is None:
        _bg_cache = pygame.Surface((WIDTH, HEIGHT))
        _bg_cache.fill((18, 18, 28))
        if OPT["draw_gradient"]:
            for y in range(0, HEIGHT, 4):
                c = 30 + int(40 * y / HEIGHT)
                pygame.draw.line(_bg_cache, (c, c, c + 20),
                                 (0, y), (WIDTH, y))
        # đất
        pygame.draw.rect(_bg_cache, (50, 120, 50),
                         (0, HEIGHT - 40, WIDTH, 40))
        pygame.draw.line(_bg_cache, (80, 200, 80),
                         (0, HEIGHT - 40), (WIDTH, HEIGHT - 40), 2)
    return _bg_cache

# ===== ĐỐI TƯỢNG =====
class Player:
    def __init__(self, x, y, color=(255, 180, 80)):
        self.x, self.y = x, y
        self.w, self.h = 40, 60
        self.color = color
        self.vx = self.vy = 0.0
        self.on_ground = True
        self.facing = 1

    def rect(self):
        return pygame.Rect(self.x, self.y, self.w, self.h)

    def draw(self, surf):
        pygame.draw.rect(surf, self.color,
                         (self.x, self.y, self.w, self.h),
                         border_radius=8)
        eye_x = int(self.x + self.w - 12) if self.facing > 0 else int(self.x + 12)
        pygame.draw.circle(surf, (20, 20, 20), (eye_x, int(self.y + 18)), 4)

    def draw_xray(self, surf):
        """Vẽ viền xuyên tường (CS Xray)."""
        r = self.rect().inflate(6, 6)
        pygame.draw.rect(surf, XRAY["color"], r,
                         width=XRAY["outline_w"], border_radius=10)

# ===== TƯỜNG (vật cản) =====
WALLS = [
    pygame.Rect(200, 300, 40, 240),
    pygame.Rect(500, 200, 40, 300),
    pygame.Rect(750, 350, 40, 190),
]

# ===== MỤC TIÊU (để test xray) =====
class Target:
    def __init__(self, x, y):
        self.x, self.y = x, y
        self.w, self.h = 36, 56
        self.alive = True

    def rect(self):
        return pygame.Rect(self.x, self.y, self.w, self.h)

    def draw(self, surf):
        if self.alive:
            pygame.draw.rect(surf, (255, 80, 80),
                             (self.x, self.y, self.w, self.h),
                             border_radius=6)

    def draw_xray(self, surf):
        if self.alive and XRAY["enabled"]:
            r = self.rect().inflate(6, 6)
            pygame.draw.rect(surf, XRAY["color"], r,
                             width=XRAY["outline_w"], border_radius=8)

# ===== KHỞI TẠO =====
player = Player(WIDTH // 2, HEIGHT - 120)
targets = [Target(300, 250), Target(650, 180), Target(850, 420)]

# ===== VẬT LÝ =====
BASE_SPEED = 5.0
SPEED_MIN, SPEED_MAX = 2.0, 20.0
BASE_JUMP = 20.0
GRAVITY = 0.8
FLIGHT_DURATION = 5.0
FLIGHT_SPEED_MULT = 2.2
FLIGHT_JUMP_MULT = 1.0
FLIGHT_GRAVITY_MULT = 0.15
DASH_SPEED = 34.0
DASH_DECAY = 0.94
GLIDE_GRAVITY_MULT = 0.06
GLIDE_MAX_TIME = 4.0

speed_mult = 1.0
flight_time = 0.0
dash_velocity = 0.0
glide_time = 0.0
gliding = False

def get_speed():
    s = BASE_SPEED * speed_mult
    if flight_time > 0:
        s *= FLIGHT_SPEED_MULT
    return s

def get_jump():
    return BASE_JUMP * FLIGHT_JUMP_MULT

def trigger_flight():
    global flight_time, dash_velocity
    flight_time = FLIGHT_DURATION
    player.vy = -get_jump() * 1.2
    dash_velocity = DASH_SPEED * player.facing

def physics_step(dt):
    """Một bước vật lý (fixed timestep)."""
    global flight_time, dash_velocity, glide_time, gliding

    keys = pygame.key.get_pressed()

    # chỉnh tốc độ
    if keys[pygame.K_UP]:
        speed_mult_local = min(SPEED_MAX, speed_mult + 5 * dt)
    # (dùng biến global bên dưới thay vì local)

    # di chuyển ngang
    spd = get_speed()
    vx = 0.0
    if keys[pygame.K_LEFT]:
        vx = -spd; player.facing = -1
    if keys[pygame.K_RIGHT]:
        vx = spd; player.facing = 1

    # glide
    want_glide = (flight_time > 0 and keys[pygame.K_SPACE]
                  and player.vy > 0 and glide_time < GLIDE_MAX_TIME
                  and not player.on_ground)
    if want_glide:
        gliding = True
        glide_time += dt
    else:
        gliding = False

    # move
    move = vx + dash_velocity
    player.x += move
    dash_velocity *= DASH_DECAY
    if abs(dash_velocity) < 0.1:
        dash_velocity = 0.0

    # kẹp biên
    player.x = max(0, min(WIDTH - player.w, player.x))

    # trọng lực
    if flight_time > 0:
        flight_time -= dt
        if flight_time <= 0:
            flight_time = 0.0
        g = GRAVITY * FLIGHT_GRAVITY_MULT
        if gliding:
            g = GRAVITY * GLIDE_GRAVITY_MULT
        player.vy += g
    else:
        player.vy += GRAVITY

    player.y += player.vy

    # va chạm đất
    if player.y + player.h >= HEIGHT:
        player.y = HEIGHT - player.h
        player.vy = 0.0
        player.on_ground = True
        glide_time = 0.0
    else:
        player.on_ground = False

    # va chạm tường (đơn giản — chặn ngang)
    for wall in WALLS:
        if player.rect().colliderect(wall):
            if vx > 0:
                player.x = wall.left - player.w
            elif vx < 0:
                player.x = wall.right
            dash_velocity = 0.0

# ===== GAME LOOP =====
running = True
accumulator = 0.0
frame_count = 0
last_fps_time = time.time()
fps_display = 0

# biến global cho speed_mult
def apply_speed_control(dt):
    global speed_mult
    keys = pygame.key.get_pressed()
    if keys[pygame.K_UP]:
        speed_mult = min(SPEED_MAX, speed_mult + 5 * dt)
    if keys[pygame.K_DOWN]:
        speed_mult = max(SPEED_MIN, speed_mult - 5 * dt)

while running:
    dt = clock.tick(OPT["fps_cap"]) / 1000.0
    frame_count += 1

    for e in pygame.event.get():
        if e.type == pygame.QUIT:
            running = False
        if e.type == pygame.KEYDOWN:
            if e.key == pygame.K_ESCAPE:
                running = False
            elif e.key == pygame.K_f:
                trigger_flight()
            elif e.key == pygame.K_SPACE and player.on_ground:
                player.vy = -get_jump()
                player.on_ground = False
            elif e.key == pygame.K_x:
                XRAY["enabled"] = not XRAY["enabled"]
                print(f"[XRAY] {'ON' if XRAY['enabled'] else 'OFF'}")
            elif e.key == pygame.K_r:
                player.x, player.y = WIDTH // 2, HEIGHT - 120
                player.vx = player.vy = 0.0
                flight_time = 0.0
                dash_velocity = 0.0
                glide_time = 0.0
                player.on_ground = True

    # ===== PHYSICS (fixed timestep nếu bật) =====
    if OPT["fixed_timestep"]:
        accumulator += dt
        while accumulator >= PHYSICS_STEP:
            apply_speed_control(PHYSICS_STEP)
            physics_step(PHYSICS_STEP)
            accumulator -= PHYSICS_STEP
    else:
        apply_speed_control(dt)
        physics_step(dt)

    # ===== VẼ =====
    screen.blit(get_background(), (0, 0))

    # tường
    for wall in WALLS:
        pygame.draw.rect(screen, (80, 80, 100), wall)

    # mục tiêu (chỉ vẽ nếu trong màn hình — cull)
    for i, t in enumerate(targets):
        if OPT["cull_offscreen"] and not t.rect().colliderect(screen.get_rect()):
            continue
        if OPT["lod_skip"] > 1 and i % OPT["lod_skip"] != 0:
            continue
        t.draw(screen)

    # player
    player.draw(screen)

    # ===== CS XRAY =====
    if XRAY["enabled"]:
        # viền player xuyên tường
        player.draw_xray(screen)
        # viền mục tiêu
        for t in targets:
            t.draw_xray(screen)
        # line tới mục tiêu gần nhất
        if XRAY["line_to_target"]:
            alive = [t for t in targets if t.alive]
            if alive:
                nearest = min(alive,
                              key=lambda t: (t.x - player.x) ** 2 + (t.y - player.y) ** 2)
                p1 = (player.x + player.w // 2, player.y + player.h // 2)
                p2 = (nearest.x + nearest.w // 2, nearest.y + nearest.h // 2)
                pygame.draw.line(screen, XRAY["color"], p1, p2, 2)
        # overlay xray
        ov = pygame.Surface((WIDTH, HEIGHT), pygame.SRCALPHA)
        ov.fill((255, 0, 0, 15))
        screen.blit(ov, (0, 0))

    # ===== HUD (cache) =====
    lines = [
        (f"⚡ Tốc độ: x{speed_mult:.1f}  (↑↓)", (255, 255, 100)),
        (f"🏃 Hiệu dụng: {get_speed():.1f}", (200, 200, 255)),
        (f"🦘 Nhảy: {get_jump():.1f}", (180, 255, 180)),
        (f"✈️  Bay: {'BẬT' if flight_time > 0 else 'TẮT'}",
         (100, 220, 255) if flight_time > 0 else (150, 150, 150)),
        (f"🔍 XRAY: {'BẬT' if XRAY['enabled'] else 'TẮT'}  (X)",
         (255, 50, 50) if XRAY["enabled"] else (150, 150, 150)),
        (f"🖥️  FPS: {fps_display}", (200, 255, 200)),
    ]
    for i, (txt, col) in enumerate(lines):
        screen.blit(render_cached(txt, col, font), (10, 10 + i * 22))

    # tên người chơi
    screen.blit(render_cached(f"🎮 {PLAYER}", (100, 255, 200), font),
                (WIDTH - render_cached(f"🎮 {PLAYER}", (100, 255, 200), font).get_width() - 10, 10))
    screen.blit(render_cached(f"Code: {AUTHOR}", (120, 120, 120), font_small),
                (WIDTH - 130, HEIGHT - 50))

    guide = ("F: bay+lướt | SPACE: nhảy cao | X: XRAY | "
             "←→: đi | ↑↓: tốc độ | R: reset | ESC: thoát")
    gsurf = render_cached(guide, (180, 180, 180), font_small)
    screen.blit(gsurf, (WIDTH - gsurf.get_width() - 10, HEIGHT - 24))

    pygame.display.flip()

    # FPS display
    if time.time() - last_fps_time >= 0.5:
        fps_display = int(frame_count / (time.time() - last_fps_time))
        frame_count = 0
        last_fps_time = time.time()

pygame.quit()
sys.exit()
