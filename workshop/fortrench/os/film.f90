! FILM - "Descent", a short film. Nothing is stored: every frame and every note is worked out as it plays.
module film
  use art
  use ocean
  use sound
  use machine, only: tapped, pressed, touching, ss
  implicit none
  real(r4) :: at = 0, shown = 0                ! where we are in the film, in seconds
  real(r4), parameter :: ends = 80
  integer, parameter :: er = 184
  integer, save :: polar_a(0:er*ss, 0:er*ss)
  real(r4), save :: polar_r(0:er*ss, 0:er*ss), skin(0:pw-1, 0:ph-1)
  logical, save :: ready_ = .false.
contains
  subroutine film_open()
    integer :: i, j
    real(r4) :: a, b, q
    at = 0; shown = 4; sea = 0.4
    call play(quiet); call play(film_tune)
    if (ready_) return
    ready_ = .true.
    do j = 0, er * ss                          ! distance and angle from the middle of the eye
      do i = 0, er * ss
        a = real(i, r4) / ss; b = real(j, r4) / ss; polar_r(i, j) = sqrt(a * a + b * b)
        q = min(a, b) / max(1.0_r4, a, b); q = q * (0.1657 - 0.0407 * q * q)
        if (b > a) q = 0.25 - q
        polar_a(i, j) = int(q * 1024)
      end do
    end do
    do j = 0, ph - 1                           ! the texture of its skin
      do i = 0, pw - 1
        a = real(i, r4) / ss - 160; b = real(j, r4) / ss - 236
        skin(i, j) = cloud(a * 0.045 + 30, b * 0.045 + 30) * 0.6 + cloud(a * 0.13 + 9, b * 0.13 + 9) * 0.4
      end do
    end do
  end subroutine
  logical function film_done()
    film_done = .false.
  end function
  real(r4) function film_time()
    film_time = at
  end function
  logical function film_touched(t)             ! show the Home button for a few seconds after a touch
    real(r4), intent(in) :: t
    film_touched = shown > 0 .or. at > ends - 3
  end function
  pure real(r4) function during(a, b, soft)    ! 1 between a and b, easing in and out
    real(r4), intent(in) :: a, b, soft
    during = smooth(a, a + soft, at) * (1 - smooth(b - soft, b, at))
  end function

  subroutine film_frame(t, dt)
    real(r4), intent(in) :: t, dt
    real(r4) :: cut
    at = at + dt; shown = shown - dt
    if (tapped) shown = 3
    if (pressed(77)) at = at + 5
    if (pressed(75)) at = max(0.0, at - 5)
    if (tapped .and. at > ends) then
      call film_open(); return
    end if
    if (at < 38.5) then
      call shallows()
    else if (at < 45.2) then
      call midnight()
    else if (at < 51.0) then
      call the_eye()
    else if (at < 56.0) then
      call the_whale()
    else
      call the_trench()
    end if
    ! dips to black hide the cuts
    cut = 1
    cut = min(cut, abs(at - 38.5) / 0.9, abs(at - 45.2) / 0.5, abs(at - 51.0) / 0.35, abs(at - 56.0) / 0.8, at / 2.5)
    if (cut < 1) call darken(cut)
    call captions()
  end subroutine
  subroutine darken(k)
    real(r4), intent(in) :: k
    call shade(0, 0, w, h, int(256 * max(0.0, min(1.0, k))))
  end subroutine

  ! ---------- 0 to 38 seconds: from the surface down past the jellyfish ----------
  subroutine shallows()
    real(r4) :: deep, a, x, y, z, yaw, rise, s, f, b(3), fog(3), m(3, 3), nx, ny
    integer :: i
    deep = 0.93 * smooth(3.0, 40.0, at)
    call water(at * 1.5, deep, 0.56 + 0.06 * sn(at * 0.02), 0.95 * (1 - smooth(20.0, 34.0, at)))
    if (at < 15) call surface(at)
    fog = light(1:3, 40, 60)
    if (at > 22) then                          ! the jellyfish light the water around them
      s = smooth(23.0, 29.0, at)
      do i = 1, 6
        call jelly_place(i, x, y, z)
        b = glowing(i); call lamp(x, y, z * 2.8, b(1) * 0.42 * s, b(2) * 0.42 * s, b(3) * 0.42 * s)
      end do
    end if
    call sub_place(x, y, z)
    yaw = 0.20 + 0.16 * sn(at * 0.022 - 0.1); rise = 0.035 * sn(at * 0.06); m = turn(yaw, 0.03 + rise * 0.5, rise)
    call spot(m, [(x - 160) * z / 330, (240 - y) * z / 330, z], 330.0, [160.0, 240.0], [0.0, 0.0, 0.98], nx, ny, a)
    if (at > 24) then
      call beam(nx, ny, 0.075 + 0.015 * sn(at * 0.13), 250.0, 0.34, 60 * smooth(24.0, 29.0, at))
    end if
    call pour()
    call specks(at, 0.0, at * 0.045, 190.0)
    if (at > 13 .and. at < 29) then            ! a shoal opens round the submarine
      s = 1 - smooth(25.0, 29.0, at)
      f = -260 * (1 - smooth(13.0, 18.0, at)) - 330 * (1 - s)
      call school(160.0, 236 - f, 190.0, at * 1.7, 90, 8.0, [130.0, 205.0, 215.0] * (1 - 0.6 * deep))
    end if
    do i = 1, 6
      if (at < 22) exit
      call jelly_place(i, x, y, z)
      b = glowing(i)
      if (mod(i, 2) == 0) call jelly(x, y, z, at * (0.36 + 0.03 * i) + i * 0.3, int(b(1)), int(b(2)), int(b(3)), 200.0)
    end do
    if (at > 4.5) then
      call sub_place(x, y, z); f = 1 - 0.85 * deep
      call draw(sub, m, [(x - 160) * z / 330, (240 - y) * z / 330, z], 330.0, [160.0, 240.0], &
        [-0.20, 0.93, -0.30], [1.15, 1.12, 1.05] * f, [0.24, 0.40, 0.50] * (0.35 + 0.65 * f), fog, 0.03)
      call pen(255, 250, 225)
      if (at > 20) call glow(nx, ny, 170 / z, 200 * smooth(20.0, 26.0, at))
      call bubbles(x, y - 20, smooth(4.5, 6.0, at) * (1 - 0.7 * smooth(8.0, 16.0, at)))
    end if
    do i = 1, 6
      if (at < 22) exit
      call jelly_place(i, x, y, z)
      b = glowing(i)
      if (mod(i, 2) == 1) call jelly(x, y, z, at * (0.36 + 0.03 * i) + i * 0.3, int(b(1)), int(b(2)), int(b(3)), 215.0)
    end do
  end subroutine
  subroutine sub_place(x, y, z)
    real(r4), intent(out) :: x, y, z
    real(r4) :: k
    k = smooth(4.5, 11.0, at)
    x = 160 + 34 * sn(at * 0.031) * k; y = -90 + 340 * k + 10 * sn(at * 0.09); z = 3.3 + 2.6 * smooth(17.0, 30.0, at)
  end subroutine
  subroutine jelly_place(i, x, y, z)           ! z is the size
    integer, intent(in) :: i
    real(r4), intent(out) :: x, y, z
    real(r4), parameter :: px_(6) = [58.0, 262.0, 292.0, 30.0, 150.0, 210.0], size_(6) = [66.0, 27.0, 44.0, 22.0, 18.0, 34.0]
    real(r4), parameter :: start(6) = [23.0, 22.0, 26.5, 24.5, 22.5, 29.5]
    z = size_(i)
    x = px_(i) + 16 * sn(at * 0.05 + i * 0.27)
    y = h + 60 - (at - start(i)) * (z * 0.62 + 22) + 10 * sn(at * 0.36 + i * 0.3)
  end subroutine
  pure function glowing(i) result(c)
    integer, intent(in) :: i
    real(r4) :: c(3)
    select case (mod(i, 3))
    case (0); c = [70.0, 215.0, 205.0]
    case (1); c = [205.0, 85.0, 230.0]
    case default; c = [90.0, 130.0, 255.0]
    end select
  end function
  subroutine surface(s)                        ! the underside of the waves, seen from below
    real(r4), intent(in) :: s
    integer :: i, j, top
    real(r4) :: d, u, v, a, b, k, far, horizon
    horizon = 58 - 75 * smooth(4.0, 14.0, s)
    top = min(gh, int(horizon))
    do j = 0, top - 2
      d = 34.0 / (horizon - j); far = 1 / (1 + d * d * 0.05); v = d * 2.0 + s * 0.35
      do i = 0, gw
        u = (i - 40) * d * 0.050 + 20
        a = cloud(u + s * 0.22, v); b = cloud(u * 1.9 + 9 - s * 0.17, v * 1.9 + s * 0.3)
        k = 1 - abs(a + b - 1) * 3.4
        if (k < 0) k = 0
        k = k * k * k * far * 175 + 24 * far * a
        d = d + 0
        light(1, i, j) = light(1, i, j) + k * 0.72; light(2, i, j) = light(2, i, j) + k; light(3, i, j) = light(3, i, j) + k * 0.94
      end do
    end do
    call lamp(182.0, horizon * 1.4 - 10, 170.0, 130.0, 150.0, 120.0)
  end subroutine
  subroutine bubbles(x, y, s)
    real(r4), intent(in) :: x, y, s
    integer :: i
    real(r4) :: f, a, bx, by
    if (s <= 0) return
    call pen(200, 245, 255)
    do i = 1, 34
      a = drift(i * 3.7_r4); f = at * (0.28 + 0.2 * a) + drift(i * 9.1_r4); f = f - floor(f)
      bx = x + 70 * (drift(i * 5.3_r4) - 0.5) + 9 * sn(f * 2 + a); by = y + 30 - f * 330
      if (i < 8) then
        call ring(bx, by, 2.0 + 3 * a, s * 170 * (1 - f))
      else
        call glow(bx, by, 2.0 + 2 * a, s * 190 * (1 - f))
      end if
    end do
  end subroutine
  subroutine beam(x, y, angle, long, wide, s)  ! a headlight shining through murky water
    real(r4), intent(in) :: x, y, angle, long, wide, s
    integer :: i, j
    real(r4) :: c, d, u, v, k, q
    c = cs(angle); d = sn(angle)
    do j = 0, gh
      do i = 0, gw
        u = (i * 4 - x) * c + (j * 4 - y) * d; v = abs((j * 4 - y) * c - (i * 4 - x) * d)
        if (u < 0 .or. u > long) cycle
        q = 1 - v / (wide * u + 5)
        if (q <= 0) cycle
        k = 1 - u / long; k = k * k * q * (2 - q) * s * (0.8 + 0.4 * cloud(i * 0.14 + at * 0.3, j * 0.14 - at * 0.2))
        light(1, i, j) = light(1, i, j) + k * 0.95; light(2, i, j) = light(2, i, j) + k; light(3, i, j) = light(3, i, j) + k * 0.82
      end do
    end do
  end subroutine

  ! ---------- 38 to 45: no light left but its own ----------
  subroutine midnight()
    real(r4) :: x, y, k, a
    integer :: i, j
    do j = 0, gh
      do i = 0, gw
        light(1:3, i, j) = [1.0, 3.0, 9.0] * (1.3 - real(j, r4) / gh)
      end do
    end do
    k = at - 38.5; x = 74 + 9 * k; y = 214 + 5 * k + 5 * sn(at * 0.1); a = 0.045 + 0.05 * sn(k * 0.11)
    call beam(x + 57, y + 7, a, 300.0, 0.30, 150.0)
    call beam(x + 57, y + 7, a, 200.0, 0.10, 90.0)
    call pour()
    call specks(at, -k * 0.03, at * 0.03, 60.0)
    call draw(sub, turn(0.235, 0.02, 0.0), [(x - 160) / 60, (240 - y) / 60, 5.6], 330.0, [160.0, 240.0], [-0.1, 0.8, -0.5], &
      [0.16, 0.20, 0.24], [0.05, 0.09, 0.13], [1.0, 3.0, 9.0], 0.02)
    call pen(420, 440, 400); call glow(x + 57, y + 7, 17.0, 255.0)
    call pen(120, 235, 255); call glow(x - 46, y - 1, 12.0, 170.0)
    do i = 1, 26                               ! tiny living lights, blinking far away
      a = sn(at * (0.09 + 0.02 * mod(i, 5)) + drift(i * 4.1_r4)); a = max(0.0, a); a = a * a * a * a
      call pen(60 + 60 * mod(i, 3), 200, 255 - 40 * mod(i, 4))
      call glow(drift(i * 7.7_r4) * w, drift(i * 2.9_r4 + 30) * h - 8 * k, 5.0, 235 * a)
    end do
  end subroutine

  ! ---------- 45 to 51: something looks back ----------
  subroutine the_eye()
    integer :: i, j, a, c, cx, cy, ix, iy, u, v
    real(r4) :: k, open_, lid, f, s, pupil, dx, dy, lit, n, r
    k = at - 45.2; cx = 160 + int(3 * sn(at * 0.3)); cy = 236
    open_ = smooth(0.7, 1.7, k) * (1 - smooth(3.55, 3.68, k) * (1 - smooth(3.75, 3.95, k))) * (1 - 0.18 * smooth(2.2, 3.0, k))
    pupil = 70 - 40 * smooth(1.6, 2.6, k); lit = smooth(0.0, 1.2, k)
    ix = int(8 * sn(k * 0.14)); iy = int(4 * sn(k * 0.23))
    do j = 0, ph - 1
      dy = real(j, r4) / ss - cy
      do i = 0, pw - 1
        dx = real(i, r4) / ss - cx; lid = open_ * 98 * (1 - (dx / 178)**2)
        if (abs(dy) < lid) then
          u = i - (cx + ix) * ss; v = j - (cy + iy) * ss; r = polar_r(abs(u), min(er * ss, abs(v))); a = polar_a(abs(u), min(er * ss, abs(v)))
          if (u < 0) a = 512 - a
          if (v < 0) a = 1024 - a
          s = min(1.0, (lid - abs(dy)) / 22); s = s * (0.72 + 0.28 * min(1.0, (lid + dy) / 60))
          f = abs(dx - ix) / 2.6     ! a slit pupil
          if (f * f + (dy - iy)**2 * 0.62 < pupil * pupil * 0.55) then
            c = rgb(1, 3, 6)
          else if (r < 90) then
            n = noise1(iand(a / 3, 255)) * 0.55 + noise1(iand(a + 77, 255)) * 0.45
            f = (0.35 + 0.85 * n) * (1 - 0.0045 * r) + 0.55 * max(0.0, 1 - abs(r - 58) / 22.0) * n
            if (r > 80) f = f * (90 - r) * 0.1
            c = rgb(int(255 * f * s * lit), int((170 - 0.7 * r) * f * s * lit), int(38 * f * s * lit))
          else
            f = max(0.0, 1 - (r - 90) / 95.0) * s * lit
            c = rgb(int(64 * f), int(80 * f), int(84 * f))
          end if
        else
          s = (abs(dy) - lid); r = polar_r(abs(i - cx * ss), min(er * ss, abs(j - cy * ss)))
          n = skin(i, j)
          f = 0.55 + 0.45 * sn((s + n * 34) * 0.034)   ! folds of skin follow the lid
          f = f * (0.3 + 0.7 * n) * max(0.0, 1.12 - r / 178.0) * lit
          if (s < 7) f = f + (7 - s) * 0.05 * lit * open_
          c = rgb(int(84 * f), int(98 * f), int(112 * f))
        end if
        px(i, j) = c
      end do
    end do
    call pen(255, 255, 255)
    if (open_ > 0.3) then
      call glow(cx + ix - 24.0, cy + iy - 26.0, 17.0, 250 * open_); call glow(cx + ix + 20.0, cy + iy + 22.0, 8.0, 110 * open_)
    end if
    call specks(at, 0.0, at * 0.02, 90.0)
  end subroutine

  ! ---------- 51 to 56: ...and it's a friend ----------
  subroutine the_whale()
    real(r4) :: k, x, y, m(3, 3), p(3), nx, ny, s
    integer :: i, j
    k = at - 51
    do j = 0, gh
      do i = 0, gw
        light(1:3, i, j) = [2.0, 9.0, 22.0] * (1.4 - 0.9 * real(j, r4) / gh)
      end do
    end do
    x = 176 + 8 * k; y = 150 + 3 * sn(at * 0.2)
    m = turn(0.22, 0.02, 0.0); p = [(x - 160) / 37.2, (240 - y) / 37.2, 12.0]
    call spot(m, p, 446.4, [160.0, 240.0], [0.0, 0.0, 0.98], nx, ny, s)
    call lamp(160.0, 280.0, 210.0, 10.0, 42.0, 62.0); call beam(nx, ny, 0.16, 260.0, 0.42, 105.0)
    call pour()
    call specks(at, 0.0, at * 0.03, 130.0)
    call show_whale(at * 0.30, [-1.7 + 0.62 * k, -0.52, 4.6], 0.235, -0.012, 0.03, 760.0, [160.0, 240.0], &
      [0.72, 0.92, 1.0], [0.16, 0.26, 0.36], [3.0, 14.0, 30.0], 0.055)
    call draw(sub, m, p, 446.4, [160.0, 240.0], [-0.1, 0.8, -0.5], &
      [0.6, 0.66, 0.7], [0.16, 0.24, 0.32], [3.0, 14.0, 30.0], 0.02)
    call pen(420, 440, 400); call glow(nx, ny, 12.0, 240.0)
  end subroutine

  ! ---------- 56 to the end: down the trench to the station ----------
  subroutine the_trench()
    real(r4) :: k, z, x, high, yaw, a, s, c(3), d(2), horizon, zoom, bz, fog(3), y, f, g, m(3, 3)
    type(mesh), save :: big
    logical, save :: made = .false.
    integer :: i, n
    if (.not. made) then
      call copy(base, big, 13.0_r4); made = .true.
    end if
    k = at - 56; zoom = 250; bz = 372
    z = 40 + 262 * smooth(-2.0, 15.5, k) + 0.5 * k
    a = smooth(9.0, 16.0, k)
    x = trench(z) * (1 - a) + (trench(bz) - 7) * a
    high = 58 - 20 * smooth(0.0, 6.0, k) + 5 * a
    yaw = ((trench(z + 26) - x) / 26 * 0.15) * (1 - a) + 0.02 * a
    fog = [3.0, 20.0, 38.0]; horizon = 206 + 20 * a
    do n = 0, gh
      f = max(0.0, 1 - abs(n * 4 - horizon) / 330)
      do i = 0, gw
        light(1:3, i, n) = fog * f * f + [0.0, 2.0, 6.0]
      end do
    end do
    s = sn(yaw); c = 0
    d = [trench(bz) - x, bz - z]
    c = [d(1) * cs(yaw) - d(2) * s, 9 - high, d(1) * s + d(2) * cs(yaw)]
    g = smooth(6.0, 13.0, k)
    call lamp(160 + c(1) * zoom / c(3), horizon - (c(2) + 4) * zoom / c(3), 60 + 4600 / c(3), 90 * g, 92 * g, 66 * g)
    call pour()
    call seabed(x, z, high, yaw, horizon, zoom, [0.52, 0.74, 0.80] * (1 + 0.35 * a), fog, 0.0068)
    ! smoking vents, glowing at the root
    do i = 9, 0, -1
      y = 74 + i * 33; if (abs(y - bz) < 30) cycle
      d = [trench(y) + merge(-17.0, 17.0, mod(i, 2) == 0) - x, y - z]
      a = d(1) * s + d(2) * cs(yaw); f = max(0.0, 1 - a * 0.0068)
      if (a < 6) cycle
      g = 160 + (d(1) * cs(yaw) - d(2) * s) * zoom / a; f = f * f * min(1.0, (a - 6) / 12)
      do n = 0, 11
        y = n / 11.0
        call pen(int(420 - 330 * y), int(190 - 50 * y), int(60 + 110 * y))
        call glow(g + 60 / a * n * (drift(n * 0.35 - at * 0.8 + i * 11) - 0.5) * 2, horizon + (high - 13 - n * 2.6) * zoom / a, &
          (120 + 95 * n) / a, 120 * f * (1 - y) * (1 - 0.4 * y))
      end do
    end do
    if (c(3) > 5) then
      call draw(big, turn(yaw * (-1), 0.0, 0.0), c, zoom, [160.0, horizon], [-0.30, 0.85, -0.42], [0.75, 0.86, 0.92], &
        [0.22, 0.34, 0.42], fog, 0.0062)
      call pen(255, 214, 130)
      do i = 1, 7                              ! halos round the domes
        a = c(3) + base%v(3, (i - 1) * 81 + 1) * 13
        if (a > 5) call glow(160 + (c(1) + base%v(1, (i - 1) * 81 + 1) * 13) * zoom / a, horizon - (c(2) + 5.5) * zoom / a, 4300 / a, 74.0)
      end do
      call pen(420, 90, 70)                    ! aircraft-style warning light
      a = c(3) + base%v(3, 1) * 13; f = sn(at * 0.5)
      if (f > 0.5) call glow(160 + c(1) * zoom / a, horizon - (c(2) + 14.0) * zoom / a, 900 / a, 255.0)
    end if
    call specks(at, -yaw * 6, at * 0.03, 130.0)
    a = smooth(11.0, 16.5, k); f = 1 - 0.80 * a   ! the submarine leads the way in
    x = 160 + 40 * sn(at * 0.045) * (1 - a) + (c(1) * zoom / c(3) + 26) * a
    y = 330 - (330 - horizon - 26) * a + 5 * sn(at * 0.13)
    g = 4.6 / f; m = turn(0.018 * cs(at * 0.045) + yaw * 0.35, 0.012, -0.03 * cs(at * 0.045))
    d = [(x - 160) * g / 330, (240 - y) * g / 330]
    call draw(sub, m, [d(1), d(2), g], 330.0, [160.0, 240.0], [-0.30, 0.86, -0.40], [0.80, 0.88, 0.92], [0.20, 0.32, 0.40], fog, 0.012)
    call pen(120, 235, 255)
    do i = -1, 1, 2
      call spot(m, [d(1), d(2), g], 330.0, [160.0, 240.0], [0.52 * i, -0.12, -0.82], x, y, a)
      call glow(x, y, 0.36 * a, 170.0)
    end do
    if (at > 71) call shade(0, 0, w, h, int(256 - 150 * smooth(71.0, 74.0, at)))
  end subroutine

  ! ---------- words ----------
  subroutine captions()
    integer :: n, s
    real(r4) :: y
    call pen(235, 252, 255)
    s = int(255 * during(1.6, 6.4, 1.2))
    if (s > 0) then
      call title('DESCENT', w / 2, 196, s, 1)
      call pen(170, 240, 255); call small('A film in Fortran', w / 2, 244, s * 9 / 10, 1)
    end if
    s = int(210 * during(7.5, 71.0, 1.0))
    if (s > 0) then                            ! the depth gauge
      y = smooth(6.0, 14.0, at) * 180 + smooth(12.0, 24.0, at) * 640 + smooth(22.0, 40.0, at) * 1530 + smooth(38.0, 58.0, at) * 5600 &
        + smooth(55.0, 71.0, at) * 2985
      n = int(y); call pen(170, 240, 255)
      call small('DEPTH', 16, h - 44, s * 3 / 4, 0)
      if (n >= 1000) then
        call small(digits(n / 1000, merge(2, 1, n >= 10000)) // ',' // digits(mod(n, 1000), 3) // ' m', 16, h - 28, s, 0)
      else
        call small(digits(n, places(n)) // ' m', 16, h - 28, s, 0)
      end if
      call line(16.0, h - 48.0, 16 + 288 * y / 10935, h - 48.0, s * 0.8, s * 0.8)
    end if
    s = int(255 * smooth(72.5, 74.5, at))
    if (s > 0) then
      call pen(235, 252, 255); call title('DESCENT', w / 2, 150, s, 1)
      call pen(170, 240, 255)
      call small('Every frame and every note', w / 2, 214, s, 1)
      call small('worked out live, in Fortran,', w / 2, 232, s, 1)
      call small('with no recordings and no pictures.', w / 2, 250, s, 1)
      if (at > ends) then
        call pen(400, 330, 200); call small('TAP TO WATCH AGAIN', w / 2, 300, 190 + int(60 * sn(at * 0.7)), 1)
      end if
    end if
  end subroutine
end module
