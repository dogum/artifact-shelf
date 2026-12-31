! FORTRENCH - the graphics engine. Everything is drawn by the CPU, one pixel at a time.
! Two layers: a coarse grid of light (soft glows, sunbeams, fog) that is smoothly enlarged and dithered,
! and sharp shapes on top (triangles, glowing lines, sprites, text).
module art
  use machine, only: r4, screen, wire, ss
  use fontdata
  implicit none
  integer, parameter :: w = 320, h = 480       ! the design is laid out on this many units
  integer, parameter :: pw = w * ss, ph = h * ss   ! and drawn on this many pixels
  integer, parameter :: gw = 80, gh = 120      ! light grid: one cell is 4 x 4 units
  integer, save :: px(0:pw-1, 0:ph-1) = 0        ! the picture being drawn
  real(r4), save :: light(4, 0:gw, 0:gh) = 0   ! red, green, blue in 0..255
  integer, save :: ink(0:255) = 0              ! the current pen colour at 256 strengths
  integer, save :: blob(0:63, 0:63), edge(0:63)
  real(r4), save :: noise1(0:256), noise2(0:64, 0:64)
  integer :: dice = 20261229
  integer, parameter :: dither(0:3, 0:3) = reshape([0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5], [4, 4])
  integer, parameter :: rb = int(z'00FF00FF'), gg = int(z'0000FF00')

  type mesh                                    ! a solid object made of triangles
    integer :: nv = 0, nt = 0
    real(r4) :: v(3, 600) = 0, n(3, 600) = 0, c(3, 600) = 0, glow(600) = 0
    integer :: t(3, 1100) = 0
  end type
contains
  ! ---------- small maths ----------
  elemental real(r4) function sn(turns)        ! sine of an angle in whole turns, good to 0.1%
    real(r4), intent(in) :: turns
    real(r4) :: f
    f = turns - floor(turns) - 0.5_r4
    f = f * (8 - 16 * abs(f))
    sn = -f * (0.775_r4 + 0.225_r4 * abs(f))
  end function
  elemental real(r4) function cs(turns)
    real(r4), intent(in) :: turns
    cs = sn(turns + 0.25_r4)
  end function
  elemental real(r4) function smooth(a, b, x)  ! eases from 0 at a to 1 at b
    real(r4), intent(in) :: a, b, x
    smooth = max(0.0_r4, min(1.0_r4, (x - a) / (b - a)))
    smooth = smooth * smooth * (3 - 2 * smooth)
  end function
  real(r4) function chance()                   ! random, 0 to 1
    dice = ieor(dice, ishft(dice, 13)); dice = ieor(dice, ishft(dice, -17)); dice = ieor(dice, ishft(dice, 5))
    chance = real(iand(ishft(dice, -7), 16777215), r4) / 16777216
  end function
  elemental real(r4) function drift(x)         ! smooth random curve, repeats every 256
    real(r4), intent(in) :: x
    integer :: i
    real(r4) :: f
    i = floor(x); f = x - i; i = iand(i, 255)
    drift = noise1(i) + (noise1(i + 1) - noise1(i)) * f * f * (3 - 2 * f)
  end function
  elemental real(r4) function cloud(x, y)      ! smooth random surface, repeats every 64
    real(r4), intent(in) :: x, y
    integer :: i, j
    real(r4) :: f, g
    i = floor(x); f = x - i; i = iand(i, 63); f = f * f * (3 - 2 * f)
    j = floor(y); g = y - j; j = iand(j, 63); g = g * g * (3 - 2 * g)
    cloud = (noise2(i, j) * (1 - f) + noise2(i + 1, j) * f) * (1 - g) + (noise2(i, j + 1) * (1 - f) + noise2(i + 1, j + 1) * f) * g
  end function
  pure function turn(yaw, pitch, roll) result(m)   ! rotation matrix, angles in turns
    real(r4), intent(in) :: yaw, pitch, roll
    real(r4) :: m(3, 3), a(3, 3), b(3, 3), c(3, 3)
    a(:, 1) = [cs(yaw), 0.0_r4, -sn(yaw)]; a(:, 2) = [0.0_r4, 1.0_r4, 0.0_r4]; a(:, 3) = [sn(yaw), 0.0_r4, cs(yaw)]
    b(:, 1) = [1.0_r4, 0.0_r4, 0.0_r4]; b(:, 2) = [0.0_r4, cs(pitch), sn(pitch)]; b(:, 3) = [0.0_r4, -sn(pitch), cs(pitch)]
    c(:, 1) = [cs(roll), sn(roll), 0.0_r4]; c(:, 2) = [-sn(roll), cs(roll), 0.0_r4]; c(:, 3) = [0.0_r4, 0.0_r4, 1.0_r4]
    m = times(times(a, b), c)
  end function
  pure function times(a, b) result(m)
    real(r4), intent(in) :: a(3, 3), b(3, 3)
    real(r4) :: m(3, 3)
    integer :: i
    do i = 1, 3
      m(:, i) = a(:, 1) * b(1, i) + a(:, 2) * b(2, i) + a(:, 3) * b(3, i)
    end do
  end function

  subroutine art_start()
    integer :: i, j
    real(r4) :: d
    do i = 0, 255
      noise1(i) = chance()
    end do
    noise1(256) = noise1(0)
    do j = 0, 63
      do i = 0, 63
        noise2(i, j) = chance()
        d = max(0.0_r4, 1 - real(i * i + j * j, r4) / 3969)
        blob(i, j) = int(255 * d * d * d)
      end do
      d = real(j, r4) / 63                     ! a jellyfish is brightest where you look along its skin
      edge(j) = int(255 * (0.16_r4 + 0.30_r4 * d**3 + 0.54_r4 * d**12))
    end do
    do i = 0, 63
      noise2(64, i) = noise2(0, i)
    end do
    do i = 0, 64
      noise2(i, 64) = noise2(i, 0)
    end do
  end subroutine

  ! ---------- the light grid ----------
  subroutine water(t, deep, sun_x, sun)        ! deep: 0 at the surface, 1 in the abyss
    real(r4), intent(in) :: t, deep, sun_x, sun
    integer :: i, j
    real(r4) :: y, d, f, u, s, ray(-40:120), c(3)
    do i = -40, 120                            ! sunbeams fan out from a point above the screen
      u = i * 0.05_r4
      s = drift(u * 9 + t * 0.10_r4) * drift(u * 23 - t * 0.16_r4 + 40)
      ray(i) = s * s * 2.4_r4 + 0.06_r4 * s
    end do
    do j = 0, gh
      y = real(j, r4) / gh; d = min(1.0_r4, deep + y * 0.55_r4 * (1.1_r4 - deep))
      f = (1 - d) * (1 - d)
      c = [2 + 34 * f * f, 7 + 128 * f * (0.45_r4 + 0.55_r4 * f), 19 + 158 * f]
      s = sun * f * (1 - 0.75_r4 * y) * 255
      do i = 0, gw
        u = (real(i, r4) / gw - sun_x) / (0.35_r4 + y) * 14 + 40
        u = max(-39.0_r4, min(118.0_r4, u))
        f = ray(int(u + 40) - 40) + (ray(int(u + 40) - 39) - ray(int(u + 40) - 40)) * (u + 40 - int(u + 40))
        f = f * s
        light(1, i, j) = c(1) + f * 0.50_r4; light(2, i, j) = c(2) + f * 0.92_r4; light(3, i, j) = c(3) + f * 0.86_r4
      end do
    end do
  end subroutine
  subroutine lamp(x, y, r, red, green, blue)   ! a soft pool of light, in screen pixels
    real(r4), intent(in) :: x, y, r, red, green, blue
    integer :: i, j
    real(r4) :: d, q
    q = 1 / (r * r)
    do j = max(0, int((y - r) / 4)), min(gh, int((y + r) / 4) + 1)
      do i = max(0, int((x - r) / 4)), min(gw, int((x + r) / 4) + 1)
        d = 1 - ((i * 4 - x)**2 + (j * 4 - y)**2) * q
        if (d <= 0) cycle
        d = d * d * d
        light(1, i, j) = light(1, i, j) + red * d; light(2, i, j) = light(2, i, j) + green * d
        light(3, i, j) = light(3, i, j) + blue * d
      end do
    end do
  end subroutine
  subroutine pour()                            ! enlarge the light grid to fill the picture
    integer, parameter :: q = 4 * ss, bits = merge(4, 2, ss == 1)   ! together they give 8 bits of fraction
    integer, save :: a(2, 0:gw, 0:gh)
    integer :: i, j, k, n, x, y, d(0:q-1), p, g, dp, dg, p1, g1, e(3)
    do j = 0, gh
      do i = 0, gw
        e = int(max(0.0_r4, min(254.0_r4, light(1:3, i, j))) * 2**bits)
        a(1, i, j) = ior(ishft(e(1), 16), e(3)); a(2, i, j) = e(2)
      end do
    end do
    do j = 0, gh - 1
      do k = 0, q - 1
        y = q * j + k
        do n = 0, q - 1                        ! dithering hides the steps between nearby shades
          d(n) = dither(iand(n, 3), iand(k, 3)) * 16 + 8
        end do
        p = a(1, 0, j) * (q - k) + a(1, 0, j + 1) * k; g = a(2, 0, j) * (q - k) + a(2, 0, j + 1) * k
        do i = 0, gw - 1
          x = q * i
          p1 = a(1, i + 1, j) * (q - k) + a(1, i + 1, j + 1) * k; g1 = a(2, i + 1, j) * (q - k) + a(2, i + 1, j + 1) * k
          dp = p1 - p; dg = g1 - g
          do n = 0, q - 1
            px(x + n, y) = ior(iand(ishft(p * q + n * dp + d(n) * 65537, -8), rb), iand(g * q + n * dg + d(n), gg))
          end do
          p = p1; g = g1
        end do
      end do
    end do
  end subroutine
  subroutine present()                         ! copy the finished picture to the graphics card
    integer :: x, y
    do y = 1, ph
      do x = 1, pw
        screen(x, y) = wire(px(x - 1, y - 1))
      end do
    end do
  end subroutine

  ! ---------- glowing shapes: they add light, and never overflow past white ----------
  elemental integer function add(a, b)         ! adds all three colours in one go
    integer, intent(in) :: a, b
    integer :: s, o
    s = iand(a, int(z'FEFEFE')) + iand(b, int(z'FEFEFE'))
    o = iand(s, int(z'1010100'))
    add = iand(ior(s, o - ishft(o, -8)), int(z'FFFFFF'))
  end function
  elemental integer function rgb(r, g, b)
    integer, intent(in) :: r, g, b
    rgb = ior(ishft(max(0, min(255, r)), 16), ior(ishft(max(0, min(255, g)), 8), max(0, min(255, b))))
  end function
  subroutine pen(r, g, b)                      ! colour at full strength; may go past 255 for a white-hot core
    integer, intent(in) :: r, g, b
    integer :: i
    do i = 0, 255
      ink(i) = rgb(r * i / 255, g * i / 255, b * i / 255)
    end do
  end subroutine
  subroutine dot(x, y, s)                      ! one soft point; x and y may fall between pixels
    real(r4), intent(in) :: x, y, s
    integer :: i, j, fx, fy, k
    if (ss > 1) then
      call glow(x, y, 1.2_r4, s); return
    end if
    if (.not. (x >= 0 .and. y >= 0 .and. x < w - 1 .and. y < h - 1)) return
    i = int(x); j = int(y); k = int(max(0.0_r4, min(255.0_r4, s)))
    fx = int((x - i) * 256); fy = int((y - j) * 256)
    px(i, j) = add(px(i, j), ink(ishft((256 - fx) * (256 - fy) * k, -16)))
    px(i+1, j) = add(px(i+1, j), ink(ishft(fx * (256 - fy) * k, -16)))
    px(i, j+1) = add(px(i, j+1), ink(ishft((256 - fx) * fy * k, -16)))
    px(i+1, j+1) = add(px(i+1, j+1), ink(ishft(fx * fy * k, -16)))
  end subroutine
  subroutine glow(xx, yy, rr, s)               ! round and soft, of radius rr
    real(r4), intent(in) :: xx, yy, rr, s
    real(r4) :: x, y, r
    integer :: i, j, v, k, q, x0, x1, a, da
    x = xx * ss; y = yy * ss; r = rr * ss
    if (.not. (r > 0.5_r4 .and. s > 0 .and. abs(x) < 9999 .and. abs(y) < 9999)) return
    k = int(min(255.0_r4, s)); da = int(65536 * 63 / r)
    x0 = max(0, int(x - r) + 1); x1 = min(pw - 1, int(x + r))
    do j = max(0, int(y - r) + 1), min(ph - 1, int(y + r))
      v = int(abs(j - y) * 63 / r)
      if (v > 63) cycle
      do i = x0, x1
        a = int(abs(i - x) * da); a = ishft(a, -16)
        if (a > 63) cycle
        q = blob(a, v)
        if (q > 0) px(i, j) = add(px(i, j), ink(ishft(q * k, -8)))
      end do
    end do
  end subroutine
  subroutine line(xa, ya, xb, yb, sa, sb)      ! smooth glowing line; strength fades from sa to sb
    real(r4), intent(in) :: xa, ya, xb, yb, sa, sb
    real(r4) :: x0, y0, x1, y1, s0, s1, g, ds, y, s
    logical :: steep
    integer :: i, j, a, i0, i1, f, k, n
    if (.not. (max(abs(xa), abs(xb), abs(ya), abs(yb)) < 4000)) return
    steep = abs(yb - ya) > abs(xb - xa)
    x0 = xa * ss; y0 = ya * ss; x1 = xb * ss; y1 = yb * ss; s0 = sa; s1 = sb
    if (steep) then
      x0 = ya * ss; y0 = xa * ss; x1 = yb * ss; y1 = xb * ss
    end if
    if (x0 > x1) then
      g = x0; x0 = x1; x1 = g; g = y0; y0 = y1; y1 = g; g = s0; s0 = s1; s1 = g
    end if
    if (x1 - x0 < 0.01_r4 .or. x1 + 1 < 0) return
    g = (y1 - y0) / (x1 - x0); ds = (s1 - s0) / (x1 - x0)
    i0 = max(0, int(x0 + 1)); i1 = min(merge(ph, pw, steep) - 1, int(x1 + 1))
    do i = i0, i1
      y = y0 + g * (i - x0); s = s0 + ds * (i - x0)
      if (y < 0) cycle
      j = int(y); f = int((y - j) * 256); k = max(0, min(255, int(s)))
      if (j + ss >= merge(pw, ph, steep)) cycle
      do a = 0, ss                             ! the first and last pixel across are partly covered
        n = 256
        if (a == 0) n = 256 - f
        if (a == ss) n = f
        if (steep) then
          px(j + a, i) = add(px(j + a, i), ink(ishft(k * n, -8)))
        else
          px(i, j + a) = add(px(i, j + a), ink(ishft(k * n, -8)))
        end if
      end do
    end do
  end subroutine
  subroutine ring(x, y, r, s)                  ! smooth glowing circle
    real(r4), intent(in) :: x, y, r, s
    integer :: i, n
    real(r4) :: a, b, c, d
    n = max(12, min(64, int(r)))
    a = x + r; b = y
    do i = 1, n
      c = x + r * cs(real(i, r4) / n); d = y + r * sn(real(i, r4) / n)
      call line(a, b, c, d, s, s)
      a = c; b = d
    end do
  end subroutine

  ! ---------- solid shapes ----------
  subroutine shade(x, y, wide, tall, k)        ! darken a rectangle to k/256 of its brightness
    integer, intent(in) :: x, y, wide, tall, k
    integer :: i, j, p
    do j = max(0, y * ss), min(ph - 1, (y + tall) * ss - 1)
      do i = max(0, x * ss), min(pw - 1, (x + wide) * ss - 1)
        p = px(i, j)
        px(i, j) = ior(iand(ishft(iand(p, rb) * k, -8), rb), iand(ishft(iand(p, gg) * k, -8), gg))
      end do
    end do
  end subroutine
  subroutine frame(x, y, wide, tall, s)        ! glowing outline with cut corners
    integer, intent(in) :: x, y, wide, tall
    real(r4), intent(in) :: s
    real(r4) :: a, b, c, d
    a = x; b = y; c = x + wide - 1; d = y + tall - 1
    call line(a + 5, b, c - 5, b, s, s); call line(a + 5, d, c - 5, d, s, s)
    call line(a, b + 5, a, d - 5, s, s); call line(c, b + 5, c, d - 5, s, s)
    call line(a, b + 5, a + 5, b, s, s); call line(c - 5, b, c, b + 5, s, s)
    call line(a, d - 5, a + 5, d, s, s); call line(c - 5, d, c, d - 5, s, s)
  end subroutine
  subroutine tri(a, b, c, ca, cb, cc)          ! smooth-shaded triangle; colours are 0..255
    real(r4), intent(in) :: a(2), b(2), c(2), ca(3), cb(3), cc(3)
    real(r4) :: p(2, 3), q(3, 3), area, dx(3), dy(3), xa, xb, o(3), f
    integer :: y, x, y0, y1, x0, x1, r, g, u, dr, dg, du, i
    p(:, 1) = a * ss; p(:, 2) = b * ss; p(:, 3) = c * ss; q(:, 1) = ca; q(:, 2) = cb; q(:, 3) = cc
    do i = 1, 3                                ! sort the corners from top to bottom
      x = merge(2, 1, i == 2)
      if (p(2, x) > p(2, x + 1)) then
        do r = 1, 2
          f = p(r, x); p(r, x) = p(r, x + 1); p(r, x + 1) = f
        end do
        do r = 1, 3
          f = q(r, x); q(r, x) = q(r, x + 1); q(r, x + 1) = f
        end do
      end if
    end do
    area = (p(1, 2) - p(1, 1)) * (p(2, 3) - p(2, 1)) - (p(1, 3) - p(1, 1)) * (p(2, 2) - p(2, 1))
    if (.not. (abs(area) > 0.01_r4 .and. abs(area) < 1.6e7_r4)) return
    y0 = max(0, int(p(2, 1) + 1000.5_r4) - 1000); y1 = min(ph - 1, int(p(2, 3) + 1000.5_r4) - 1001)
    if (p(2, 1) < -900 .or. p(2, 1) > ph .or. p(2, 3) > 4000) return
    dx = ((q(:, 2) - q(:, 1)) * (p(2, 3) - p(2, 1)) - (q(:, 3) - q(:, 1)) * (p(2, 2) - p(2, 1))) / area
    dy = ((q(:, 3) - q(:, 1)) * (p(1, 2) - p(1, 1)) - (q(:, 2) - q(:, 1)) * (p(1, 3) - p(1, 1))) / area
    dr = int(dx(1) * 65536); dg = int(dx(2) * 65536); du = int(dx(3) * 65536)
    do y = y0, y1
      f = y + 0.5_r4
      xa = p(1, 1) + (p(1, 3) - p(1, 1)) * (f - p(2, 1)) / (p(2, 3) - p(2, 1))
      if (f < p(2, 2)) then
        xb = p(1, 1) + (p(1, 2) - p(1, 1)) * (f - p(2, 1)) / (p(2, 2) - p(2, 1))
      else
        xb = p(1, 2) + (p(1, 3) - p(1, 2)) * (f - p(2, 2)) / max(1e-6_r4, p(2, 3) - p(2, 2))
      end if
      if (xa > xb) then
        f = xa; xa = xb; xb = f; f = y + 0.5_r4
      end if
      x0 = int(max(0.0_r4, xa + 0.5_r4)); x1 = int(min(real(pw, r4), xb + 0.5_r4)) - 1
      if (xb < 0 .or. x1 < x0) cycle
      o = q(:, 1) + dx * (x0 + 0.5_r4 - p(1, 1)) + dy * (f - p(2, 1))
      r = int(max(0.0_r4, min(255.0_r4, o(1))) * 65536); g = int(max(0.0_r4, min(255.0_r4, o(2))) * 65536)
      u = int(max(0.0_r4, min(255.0_r4, o(3))) * 65536)
      ! keep the far end in range too, so rounding can never wrap a colour round
      i = x1 - x0
      if (i > 0) then
        o = o + dx * i
        dr = (int(max(0.0_r4, min(255.0_r4, o(1))) * 65536) - r) / i
        dg = (int(max(0.0_r4, min(255.0_r4, o(2))) * 65536) - g) / i
        du = (int(max(0.0_r4, min(255.0_r4, o(3))) * 65536) - u) / i
      end if
      do x = x0, x1
        px(x, y) = ior(iand(r, int(z'FF0000')), ior(iand(ishft(g, -8), gg), ishft(u, -16)))
        r = r + dr; g = g + dg; u = u + du
      end do
    end do
  end subroutine

  ! ---------- 3D objects ----------
  subroutine lathe(m, n, z, r, squash, color, glows)   ! spin a profile round the z axis
    type(mesh), intent(inout) :: m
    integer, intent(in) :: n
    real(r4), intent(in) :: z(:), r(:), squash, color(:, :), glows(:)
    integer :: i, j, b, k
    real(r4) :: a, s, q
    b = m%nv
    do i = 1, size(z)
      k = min(size(z), i + 1); j = max(1, i - 1)
      s = -(r(k) - r(j)) / sign(max(1e-3_r4, abs(z(k) - z(j))), z(k) - z(j))
      q = 1 / sqrt(1 + s * s)
      do j = 0, n - 1
        a = real(j, r4) / n; m%nv = m%nv + 1
        m%v(:, m%nv) = [r(i) * cs(a), r(i) * sn(a) * squash, z(i)]
        m%n(:, m%nv) = [cs(a) * q, sn(a) * q, s * q]
        m%c(:, m%nv) = color(:, i); m%glow(m%nv) = glows(i)
      end do
    end do
    do i = 0, size(z) - 2
      do j = 0, n - 1
        k = mod(j + 1, n)
        m%t(:, m%nt + 1) = [b + i * n + j, b + i * n + k, b + (i + 1) * n + j] + 1
        m%t(:, m%nt + 2) = [b + i * n + k, b + (i + 1) * n + k, b + (i + 1) * n + j] + 1
        m%nt = m%nt + 2
      end do
    end do
  end subroutine
  subroutine copy(from, to, scale)             ! a second, resized object
    type(mesh), intent(in) :: from
    type(mesh), intent(inout) :: to
    real(r4), intent(in) :: scale
    integer :: i
    to%nv = from%nv; to%nt = from%nt
    do i = 1, from%nv
      to%v(:, i) = from%v(:, i) * scale; to%n(:, i) = from%n(:, i); to%c(:, i) = from%c(:, i); to%glow(i) = from%glow(i)
    end do
    do i = 1, from%nt
      to%t(:, i) = from%t(:, i)
    end do
  end subroutine
  subroutine plate(m, a, b, c, d, color)       ! flat four-cornered fin, visible from both sides
    type(mesh), intent(inout) :: m
    real(r4), intent(in) :: a(3), b(3), c(3), d(3), color(3)
    real(r4) :: n(3), u(3), v(3)
    integer :: i, k
    u = b - a; v = c - a
    n = [u(2) * v(3) - u(3) * v(2), u(3) * v(1) - u(1) * v(3), u(1) * v(2) - u(2) * v(1)]
    n = n / sqrt(sum(n * n) + 1e-9_r4); k = m%nv
    m%v(:, k + 1) = a; m%v(:, k + 2) = b; m%v(:, k + 3) = c; m%v(:, k + 4) = d
    do i = 1, 4
      m%n(:, k + i) = n; m%c(:, k + i) = color; m%glow(k + i) = 0
    end do
    m%t(:, m%nt + 1) = [k + 1, k + 2, k + 3]; m%t(:, m%nt + 2) = [k + 1, k + 3, k + 4]
    m%nv = m%nv + 4; m%nt = m%nt + 2
  end subroutine
  subroutine draw(m, spin, at, zoom, mid, sun, key, fill, fog, thick)
    ! at: position in front of the camera; mid: where the camera points on screen; thick: fog per unit of distance
    type(mesh), intent(in) :: m
    real(r4), intent(in) :: spin(3, 3), at(3), zoom, mid(2), sun(3), key(3), fill(3), fog(3), thick
    real(r4) :: p(3), n(3), s(2, 600), c(3, 600), z(600), depth(1100), d, l, f
    integer :: order(1100), i, j, k, g, a(3), nt
    do i = 1, m%nv
      p = spin(:, 1) * m%v(1, i) + spin(:, 2) * m%v(2, i) + spin(:, 3) * m%v(3, i) + at
      n = spin(:, 1) * m%n(1, i) + spin(:, 2) * m%n(2, i) + spin(:, 3) * m%n(3, i)
      z(i) = p(3); d = zoom / max(0.05_r4, p(3))
      s(:, i) = [mid(1) + p(1) * d, mid(2) - p(2) * d]
      l = n(1) * sun(1) + n(2) * sun(2) + n(3) * sun(3)
      l = max(0.0_r4, l) + 0.10_r4 * abs(l)
      f = 1 - abs(n(3)); f = f * f * f         ! light catching the rim
      c(:, i) = m%c(:, i) * (key * l + fill * (0.65_r4 + 0.35_r4 * n(2)) + fill * f * 1.5_r4) * (1 - m%glow(i)) &
        + m%c(:, i) * m%glow(i)
      f = max(0.0_r4, 1 - max(0.0_r4, p(3)) * thick); f = f * f * (1 - m%glow(i)) + m%glow(i) * f
      c(:, i) = fog + (c(:, i) - fog) * f
    end do
    nt = 0
    do i = 1, m%nt
      a = m%t(:, i)
      if (min(z(a(1)), z(a(2)), z(a(3))) < 0.06_r4) cycle
      nt = nt + 1; order(nt) = i; depth(nt) = z(a(1)) + z(a(2)) + z(a(3))
    end do
    g = nt / 2                                 ! shell sort, far to near
    do while (g > 0)
      do i = g + 1, nt
        d = depth(i); k = order(i); j = i
        do
          if (j <= g) exit
          if (depth(j - g) >= d) exit
          depth(j) = depth(j - g); order(j) = order(j - g); j = j - g
        end do
        depth(j) = d; order(j) = k
      end do
      g = merge(1, int(g / 2.2_r4), g == 2)
    end do
    do i = 1, nt
      a = m%t(:, order(i))
      call tri(s(:, a(1)), s(:, a(2)), s(:, a(3)), c(:, a(1)), c(:, a(2)), c(:, a(3)))
    end do
  end subroutine

  subroutine spot(spin, at, zoom, mid, point, x, y, s)   ! where a point on an object lands on the screen
    real(r4), intent(in) :: spin(3, 3), at(3), zoom, mid(2), point(3)
    real(r4), intent(out) :: x, y, s
    real(r4) :: p(3)
    p = spin(:, 1) * point(1) + spin(:, 2) * point(2) + spin(:, 3) * point(3) + at
    s = zoom / max(0.05_r4, p(3)); x = mid(1) + p(1) * s; y = mid(2) - p(2) * s
  end subroutine

  ! ---------- text ----------
  subroutine glyphs(text, x, y, s, xs, bits, tall, wide)
    character(*), intent(in) :: text
    integer, intent(in) :: x, y, s, xs(0:95), bits(0:), tall
    integer, intent(out) :: wide
    integer :: i, k, c, j, a, b, n
    k = x * ss
    do i = 1, len(text)
      c = iachar(text(i:i)) - 32
      if (c < 0 .or. c > 94) c = 0
      if (s > 0) then
        do n = 0, xs(c + 1) - xs(c) - 1
          if (k + n - 1 < 0 .or. k + n - 1 >= pw) cycle
          b = (xs(c) + n) * tall
          do j = 0, tall - 1
            a = iand(ishft(bits(ishft(b + j, -3)), -4 * iand(b + j, 7)), 15)
            if (a > 0 .and. y * ss + j >= 0 .and. y * ss + j < ph) &
              px(k + n - 1, y * ss + j) = add(px(k + n - 1, y * ss + j), ink(ishft(a * 17 * s, -8)))
          end do
        end do
      end if
      k = k + xs(c + 1) - xs(c) - 2
    end do
    wide = (k - x * ss) / ss
  end subroutine
  subroutine small(text, x, y, s, align)       ! align: 0 left, 1 centred on x, 2 ends at x
    character(*), intent(in) :: text
    integer, intent(in) :: x, y, s, align
    integer :: n
    call glyphs(text, x, y, 0, small_x, small_w, small_h, n)
    call glyphs(text, x - n * align / 2, y, s, small_x, small_w, small_h, n)
  end subroutine
  subroutine mono(text, x, y, s)
    character(*), intent(in) :: text
    integer, intent(in) :: x, y, s
    integer :: n
    call glyphs(text, x, y, s, mono_x, mono_w, mono_h, n)
  end subroutine
  subroutine title(text, x, y, s, align)
    character(*), intent(in) :: text
    integer, intent(in) :: x, y, s, align
    integer :: n
    call glyphs(text, x, y, 0, title_x, title_w, title_h, n)
    call glyphs(text, x - n * align / 2, y, s, title_x, title_w, title_h, n)
  end subroutine
  pure integer function places(v)              ! how many digits a number needs
    integer, intent(in) :: v
    integer :: k
    k = abs(v) / 10; places = 1
    do while (k > 0)
      places = places + 1; k = k / 10
    end do
  end function
  pure function digits(v, n) result(s)         ! a whole number as n characters, padded with zeros
    integer, intent(in) :: v, n
    character(n) :: s
    integer :: i, k
    k = abs(v)
    do i = n, 1, -1
      s(i:i) = achar(48 + mod(k, 10)); k = k / 10
    end do
  end function
end module
