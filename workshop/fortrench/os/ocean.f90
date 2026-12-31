! FORTRENCH - everything that lives in the sea. All of it is formulas: there are no image files.
module ocean
  use art
  implicit none
  type(mesh), save :: sub, whale, base, posed
  real(r4), save :: snow(4, 140)               ! drifting specks: x, y, distance, twinkle
  integer, parameter :: ms = 256               ! sea floor map size
  integer, save :: ground(0:ms-1, 0:ms-1), tint(0:ms-1, 0:ms-1)
contains
  subroutine ocean_start()
    integer :: i
    do i = 1, size(snow, 2)
      snow(:, i) = [chance(), chance(), 0.25_r4 + 0.75_r4 * chance(), chance()]
    end do
    call build_sub(); call build_whale(); call build_base(); call build_ground()
  end subroutine

  subroutine build_sub()                       ! the research submarine "Backus", nose towards +z
    real(r4) :: c(3, 10), g(10), hull(3), dark(3), z(10), r(10)
    integer :: i, k, s
    hull = [255.0, 158.0, 38.0]; dark = [66.0, 58.0, 70.0]
    z = [1.02, 0.98, 0.84, 0.62, 0.58, 0.10, -0.30, -0.36, -0.78, -1.0]
    r = [0.0, 0.13, 0.27, 0.355, 0.375, 0.40, 0.375, 0.36, 0.20, 0.09]
    do i = 1, 10
      c(:, i) = hull
    end do
    c(:, 1) = [225.0, 255.0, 255.0]; c(:, 2) = [170.0, 245.0, 255.0]; c(:, 3) = [60.0, 190.0, 225.0]
    c(:, 4) = dark; c(:, 7) = dark; c(:, 10) = dark
    g = 0; g(1:3) = [1.0, 0.95, 0.75]
    call lathe(sub, 14, z, r, 0.94_r4, c, g)
    do s = -1, 1, 2                            ! two engines, glowing at the back
      k = sub%nv
      c(:, 1) = hull; c(:, 2) = hull; c(:, 3) = dark; c(:, 4) = [90.0, 240.0, 255.0]; c(:, 5) = [215.0, 255.0, 255.0]
      g(1:5) = [0.0, 0.0, 0.0, 1.0, 1.0]
      call lathe(sub, 8, [0.12_r4, 0.0_r4, -0.46_r4, -0.50_r4, -0.50_r4], &
        [0.02_r4, 0.13_r4, 0.13_r4, 0.11_r4, 0.0_r4], 1.0_r4, c(:, 1:5), g(1:5))
      sub%v(1, k+1:sub%nv) = sub%v(1, k+1:sub%nv) + 0.52 * s
      sub%v(2, k+1:sub%nv) = sub%v(2, k+1:sub%nv) - 0.12
      sub%v(3, k+1:sub%nv) = sub%v(3, k+1:sub%nv) - 0.30
      call plate(sub, [0.30_r4 * s, -0.08_r4, 0.02_r4], [0.52_r4 * s, -0.11_r4, -0.30_r4], &
        [0.52_r4 * s, -0.11_r4, -0.62_r4], [0.30_r4 * s, -0.08_r4, -0.55_r4], hull * 0.55)
    end do
    k = sub%nv                                 ! tower
    c(:, 1) = dark; c(:, 2) = hull; c(:, 3) = hull; c(:, 4) = hull * 0.7; g(1:4) = 0
    call lathe(sub, 8, [0.60_r4, 0.58_r4, 0.44_r4, 0.345_r4], [0.0_r4, 0.13_r4, 0.15_r4, 0.18_r4], 1.7_r4, c(:, 1:4), g(1:4))
    do i = k + 1, sub%nv                       ! stand it upright
      sub%v(:, i) = [sub%v(1, i), sub%v(3, i), sub%v(2, i) + 0.12_r4]
      sub%n(:, i) = [sub%n(1, i), sub%n(3, i), sub%n(2, i)]
    end do
    call plate(sub, [0.0_r4, 0.18_r4, -0.62_r4], [0.0_r4, 0.52_r4, -0.92_r4], [0.0_r4, 0.52_r4, -1.08_r4], &
      [0.0_r4, 0.05_r4, -0.98_r4], hull)
  end subroutine
  subroutine build_whale()
    real(r4) :: c(3, 13), g(13), z(13), r(13), s
    integer :: i
    z = [1.0, 0.97, 0.88, 0.72, 0.5, 0.25, 0.0, -0.25, -0.5, -0.7, -0.88, -1.02, -1.1]
    r = [0.0, 0.07, 0.13, 0.175, 0.205, 0.215, 0.205, 0.175, 0.13, 0.085, 0.048, 0.026, 0.0]
    do i = 1, 13
      c(:, i) = [86.0, 118.0, 150.0]
    end do
    g = 0
    call lathe(whale, 16, z, r, 0.86_r4, c, g)
    do i = 1, whale%nv                         ! pale belly
      if (whale%n(2, i) < -0.25) whale%c(:, i) = [178.0, 205.0, 214.0]
    end do
    do i = -1, 1, 2
      s = i
      call plate(whale, [0.0_r4, 0.01_r4, -1.0_r4], [0.10_r4 * s, 0.01_r4, -1.0_r4], [0.36_r4 * s, 0.02_r4, -1.26_r4], &
        [0.02_r4 * s, 0.01_r4, -1.14_r4], [80.0_r4, 112.0_r4, 145.0_r4])
      call plate(whale, [0.17_r4 * s, -0.07_r4, 0.52_r4], [0.42_r4 * s, -0.20_r4, 0.30_r4], [0.46_r4 * s, -0.23_r4, 0.16_r4], &
        [0.18_r4 * s, -0.09_r4, 0.34_r4], [80.0_r4, 112.0_r4, 145.0_r4])
    end do
    call plate(whale, [0.0_r4, 0.15_r4, -0.30_r4], [0.0_r4, 0.25_r4, -0.48_r4], [0.0_r4, 0.23_r4, -0.54_r4], &
      [0.0_r4, 0.12_r4, -0.52_r4], [80.0_r4, 112.0_r4, 145.0_r4])
  end subroutine
  subroutine build_base()                      ! Fortrench Station, on the sea floor; +z is up until it's posed
    real(r4) :: c(3, 9), g(9), at(4, 7), z(9), r(9), a
    integer :: i, k, n
    at = reshape([0.0, 0.0, 1.0, 1.0, 1.45, 0.35, 0.55, 0.6, -1.35, 0.5, 0.62, 0.55, 0.75, -1.15, 0.42, 0.45, &
      -0.85, -1.05, 0.5, 0.5, 2.3, -0.5, 0.36, 0.4, -2.2, -0.35, 0.4, 0.42], [4, 7])
    do n = 1, 7
      do i = 1, 9                              ! a dome with two bands of lit windows
        a = (9 - i) / 8.0 * 0.25
        z(i) = at(4, n) * sn(a); r(i) = at(3, n) * cs(a)
        c(:, i) = [88.0, 104.0, 124.0]; g(i) = 0
        if (i == 4 .or. i == 7) then
          c(:, i) = [255.0, 214.0, 130.0]; g(i) = 1
        end if
      end do
      c(:, 1) = [120.0, 255.0, 240.0]; g(1) = 1
      k = base%nv
      call lathe(base, 9, z, r, 1.0_r4, c, g)
      base%v(1, k+1:base%nv) = base%v(1, k+1:base%nv) + at(1, n)
      base%v(2, k+1:base%nv) = base%v(2, k+1:base%nv) + at(2, n)
    end do
    do i = 1, base%nv                          ! stand it up: z becomes y
      base%v(:, i) = [base%v(1, i), base%v(3, i), base%v(2, i)]
      base%n(:, i) = [base%n(1, i), base%n(3, i), base%n(2, i)]
    end do
  end subroutine
  subroutine build_ground()                    ! ridges either side of a winding trench
    integer :: i, j
    real(r4) :: x, y, f, d, s
    do j = 0, ms - 1
      do i = 0, ms - 1
        x = i / 4.0; y = j / 4.0
        f = cloud(x * 0.25, y * 0.25) * 0.55 + cloud(x, y) * 0.25 + cloud(x * 2, y * 2) * 0.13 + cloud(x * 4, y * 4) * 0.07
        d = abs(i - trench(real(j, r4)))
        s = smooth(9.0_r4, 62.0_r4, d)
        ground(i, j) = int(20 * f + s * (70 + 175 * f))
      end do
    end do
    do j = 0, ms - 1
      do i = 0, ms - 1                         ! light from the upper left
        f = ground(i, j) - ground(iand(i + 1, 255), iand(j + 1, 255))
        s = 92 + f * 9 + 46 * cloud(i * 1.7_r4, j * 1.7_r4)
        tint(i, j) = int(max(14.0_r4, min(178.0_r4, s)))
      end do
    end do
  end subroutine
  elemental real(r4) function trench(z)        ! where the middle of the trench is
    real(r4), intent(in) :: z
    trench = 128 + 30 * sn(z / 256) + 13 * sn(z / 128 + 0.3)
  end function

  ! ---------- things to draw ----------
  subroutine specks(t, dx, dy, s)              ! "marine snow", drifting past the window
    real(r4), intent(in) :: t, dx, dy, s
    integer :: i
    real(r4) :: x, y, d
    call pen(200, 240, 255)
    do i = 1, size(snow, 2)
      d = snow(3, i)
      x = snow(1, i) + (dx + 0.02 * sn(t * 0.05 + snow(4, i))) * d; y = snow(2, i) + dy * d
      x = (x - floor(x)) * (w + 8) - 4; y = (y - floor(y)) * (h + 8) - 4
      if (d > 0.93) then
        call glow(x, y, 4.5_r4, s * 0.55)
      else
        call dot(x, y, s * d * d * (0.7 + 0.3 * sn(t * 0.7 + snow(4, i) * 5)))
      end if
    end do
  end subroutine

  subroutine jelly(x, y, size_, t, r, g, b, s)   ! a jellyfish: pulsing glass bell, frills, arms and tentacles
    real(r4), intent(in) :: x, y, size_, t, s
    integer, intent(in) :: r, g, b
    real(r4) :: beat, wide, tall, v, hw, a, px0, py0, qx, qy, sway, f, k
    integer :: i, j, x0, x1, n, q, y0
    if (x < -2 * size_ .or. x > w + 2 * size_ .or. y < -2 * size_ .or. y > h + 4 * size_) then
      if (y < -4 * size_ .or. y > h + 2 * size_ .or. abs(x - w / 2) > w) return
    end if
    beat = sn(t); beat = beat * (0.75 + 0.25 * beat)
    wide = size_ * (1 + 0.13 * beat); tall = size_ * (0.92 - 0.13 * beat)
    call pen(r, g, b)
    ! tentacles
    do i = -5, 5
      px0 = x + wide * 0.17 * i; py0 = y + tall * 0.06 * (1 - (i / 5.5)**2)
      do j = 1, 14
        f = j / 14.0
        sway = sn(t * 0.55 - f * 0.9 + i * 0.13) * f * size_ * 0.32 + sn(t * 0.23 - f * 0.5 + i * 0.31) * f * size_ * 0.22
        qx = x + wide * 0.17 * i * (1 - 0.25 * f) + sway; qy = y + f * size_ * (2.5 + 0.5 * sn(i * 0.37)) * (1 - 0.06 * beat)
        call line(px0, py0, qx, qy, s * 0.62 * (1 - (j - 1) / 14.0), s * 0.62 * (1 - f))
        px0 = qx; py0 = qy
      end do
    end do
    ! frilly arms in the middle
    do i = -1, 1
      do j = 0, 15
        f = j / 15.0
        qx = x + i * size_ * 0.16 + sn(t * 0.5 - f * 0.8 + i * 0.2) * f * size_ * 0.2
        qy = y - size_ * 0.12 + f * size_ * 1.45
        call glow(qx, qy, size_ * 0.15 * (1.15 - f) * (1 + 0.35 * sn(f * 4 + i * 0.3 - t * 0.4)) + 1, s * 0.42 * (1 - 0.6 * f))
      end do
    end do
    ! the bell
    y0 = int((y - tall) * ss) + 1
    do j = max(0, y0), min(ph - 1, int((y + tall * 0.16) * ss))
      v = (real(j, r4) / ss - y) / tall
      if (v < 0) then
        hw = wide * sqrt(max(0.0_r4, 1 - v * v))
      else
        hw = wide * (1 - v * v * 9)
      end if
      if (hw < 1) cycle
      x0 = max(0, int((x - hw) * ss) + 1); x1 = min(pw - 1, int((x + hw) * ss)); k = 63 / (hw * ss)
      a = s * (0.72 + 0.28 * abs(v))
      if (v > 0) a = a * (1 - v * 5.5)
      n = int(a)
      do i = x0, x1
        q = edge(min(63, int(abs(i - x * ss) * k)))
        px(i, j) = add(px(i, j), ink(ishft(q * n, -8)))
      end do
    end do
    do i = -3, 3                               ! ribs
      px0 = x; py0 = y - tall
      do j = 1, 7
        f = j / 7.0; a = f * 0.25
        qx = x + wide * sn(a) * i / 3.4; qy = y - tall * cs(a)
        call line(px0, py0, qx, qy, s * 0.20, s * 0.26)
        px0 = qx; py0 = qy
      end do
    end do
    call pen(min(500, r + 160), min(500, g + 160), min(500, b + 160))
    do i = -6, 6                               ! lights round the rim
      a = i / 6.2
      call glow(x + wide * a, y + tall * 0.07 * (1 - a * a), 1.4 + size_ * 0.035, s * (0.5 + 0.5 * sn(t * 0.8 + i * 0.17)))
    end do
    call glow(x - wide * 0.30, y - tall * 0.60, size_ * 0.30, s * 0.34)
    call glow(x, y - tall * 0.34, size_ * 0.42, s * 0.42)
  end subroutine

  subroutine fish(x, y, ax, ay, size_, c)      ! ax, ay: which way it's heading
    real(r4), intent(in) :: x, y, ax, ay, size_, c(3)
    real(r4) :: a(2), n(2), d(2), k
    k = size_ / max(0.01_r4, sqrt(ax * ax + ay * ay))
    d = [ax, ay] * k; n = [-d(2), d(1)] * 0.30; a = [x, y]
    call tri(a + d, a + n - 0.1 * d, a - n - 0.1 * d, c * 1.25, c, c * 0.8)
    call tri(a - d, a + n - 0.1 * d, a - n - 0.1 * d, c * 0.5, c, c * 0.8)
    call tri(a - 0.75 * d, a - 1.5 * d + 1.25 * n, a - 1.5 * d - 1.25 * n, c * 0.7, c * 0.45, c * 0.35)
  end subroutine
  subroutine school(cx, cy, r, t, n, size_, c)   ! a shoal that turns as one
    real(r4), intent(in) :: cx, cy, r, t, size_, c(3)
    integer, intent(in) :: n
    integer :: i
    real(r4) :: a, b, x, y, x2, y2, u, f
    do i = 1, n
      a = drift(i * 7.3_r4); b = drift(i * 3.1_r4 + 100); f = 0.35 + 0.65 * drift(i * 5.7_r4 + 50)
      u = t * (0.050 + 0.012 * b) + a * 0.75
      x = cx + r * (cs(u) * (0.55 + 0.6 * b) + 0.24 * sn(u * 3 + b)); y = cy + r * 0.46 * (sn(u * 2) * (0.3 + 0.8 * a) + 0.55 * sn(u + b))
      u = u + 0.004
      x2 = cx + r * (cs(u) * (0.55 + 0.6 * b) + 0.24 * sn(u * 3 + b)); y2 = cy + r * 0.46 * (sn(u * 2) * (0.3 + 0.8 * a) + 0.55 * sn(u + b))
      call fish(x, y, x2 - x, y2 - y, size_ * (0.6 + 0.6 * f), c * (0.45 + 0.75 * f))
    end do
  end subroutine

  subroutine show_whale(t, at, yaw, pitch, roll, zoom, mid, key, fill, fog, thick)
    real(r4), intent(in) :: t, at(3), yaw, pitch, roll, zoom, mid(2), key(3), fill(3), fog(3), thick
    integer :: i
    real(r4) :: z, a
    call copy(whale, posed, 1.0_r4)
    do i = 1, posed%nv                         ! swim: a wave runs down to the tail
      z = posed%v(3, i); a = max(0.0_r4, 0.55 - z)
      posed%v(2, i) = posed%v(2, i) + 0.085 * a * a * sn(t + z * 0.28)
    end do
    call draw(posed, turn(yaw, pitch, roll), at, zoom, mid, [-0.25_r4, 0.93_r4, -0.26_r4], key, fill, fog, thick)
  end subroutine

  subroutine seabed(x, z, high, yaw, horizon, zoom, lit, fog, thick)   ! fly over the sea floor
    ! draws columns from near to far, each hill hiding what's behind it
    real(r4), intent(in) :: x, z, high, yaw, horizon, zoom, lit(3), fog(3), thick
    integer :: i, y, top, k, g, u, v, c, n
    real(r4) :: d, s, dx, dz, f, step, q, near, a, tex, dt
    s = sn(yaw); a = cs(yaw)
    do i = 0, pw - 1, ss
      dx = (real(i, r4) / ss - w / 2) / zoom
      dz = a - dx * s; dx = dx * a + s
      top = ph; d = 3 + 0.9 * dither(iand(i / ss, 3), 1) / 16.0; step = 0.7
      do k = 1, 105
        u = iand(int(x + dx * d + 4096), 255); v = iand(int(z + dz * d + 4096), 255)
        g = ground(u, v)
        y = int((horizon + (high - g) * zoom / d) * ss)
        if (y < top) then
          y = max(0, y)
          f = max(0.0_r4, 1 - d * thick); f = f * f
          near = max(0.0_r4, 1 - d * 0.012); q = tint(u, v) * f * (0.75 + 0.55 * near * near)
          if (top - y < 4 * ss) then
            c = rgb(int(fog(1) * (1 - f) + lit(1) * q), int(fog(2) * (1 - f) + lit(2) * q), int(fog(3) * (1 - f) + lit(3) * q))
            do n = y, top - 1
              px(i:i+ss-1, n) = c
            end do
          else                                 ! a cliff: show layers of rock
            dt = d / (zoom * ss) * 0.22; tex = (high + (horizon - real(y, r4) / ss) * d / zoom) * 0.22 + 64 + 2.5 * noise1(iand(u + v, 255))
            do n = y, top - 1
              near = q * (0.42 + 0.95 * noise1(iand(int(tex), 255)))
              px(i:i+ss-1, n) = rgb(int(fog(1) * (1 - f) + lit(1) * near), int(fog(2) * (1 - f) + lit(2) * near), int(fog(3) * (1 - f) + lit(3) * near))
              tex = tex - dt
            end do
          end if
          top = y
          if (y == 0) exit
        end if
        d = d + step; step = step * 1.022
      end do
    end do
  end subroutine
end module
