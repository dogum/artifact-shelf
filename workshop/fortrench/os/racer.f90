! RACER - steer the submarine "Backus" round the inside of a twisting tunnel, faster and faster.
! Drag anywhere to slide round the wall. Collect lights to charge a surge that smashes through everything.
module racer
  use art
  use ocean, only: sub, specks
  use sound
  use machine, only: touching, tapped, touch_x, key, pressed
  implicit none
  integer, parameter :: seg = 18, far = 34     ! wall panels round the tunnel, and rings drawn ahead
  real(r4), parameter :: gap = 0.55_r4         ! distance between rings
  real(r4) :: dist, speed, angle, spin_, lean, view, flash, safe, surge, charge, clock_, bonus_at, over_at
  integer :: hull, score, best = 0, last_x, last_ring, zone, combo
  logical :: running = .false., held
  character(14) :: message = ' '
  real(r4), save :: spark(6, 60) = 0
  integer :: spark_n = 1
contains
  subroutine racer_open()
    running = .false.; dist = 0; speed = 5; angle = 0.75; view = 0.75; lean = 0; spin_ = 0; flash = 0; safe = 0
    surge = 0; charge = 0; hull = 3; score = 0; last_ring = 0; zone = 0; combo = 0; clock_ = 0; bonus_at = -9; over_at = -9
    held = .false.; spark(6, :) = 0
    call play(race_tune); intensity = 0; sea = 0.25
  end subroutine
  pure integer function mixed(k, salt)         ! the course is a fixed scramble of the ring number
    integer, intent(in) :: k, salt
    mixed = k * 374761393 + salt * 668265263
    mixed = ieor(mixed, ishft(mixed, -13)) * 1274126177
    mixed = iand(ieor(mixed, ishft(mixed, -16)), 65535)
  end function
  pure real(r4) function luck(k, salt)
    integer, intent(in) :: k, salt
    luck = mixed(k, salt) / 65536.0
  end function
  pure integer function level(k)
    integer, intent(in) :: k
    level = k / 160
  end function
  pure subroutine barrier(k, t, n, from, span) ! what blocks ring k: up to two arcs of coral, in turns
    integer, intent(in) :: k
    real(r4), intent(in) :: t
    integer, intent(out) :: n
    real(r4), intent(out) :: from(2), span
    integer :: every, l
    l = level(k); every = max(9, 15 - l); n = 0; from = 0; span = 0
    if (k < 32 .or. mod(k, every) /= 0) return
    n = 1; from(1) = luck(k, 1); span = min(0.62, 0.30 + 0.04 * l + 0.18 * luck(k, 2))
    if (luck(k, 3) < 0.35) then
      n = 2; span = min(0.33, 0.17 + 0.02 * l + 0.06 * luck(k, 2)); from(2) = from(1) + 0.5
    end if
    if (l >= 1 .and. luck(k, 4) < 0.25 + 0.1 * l) from = from + t * (0.05 + 0.02 * l) * merge(1, -1, luck(k, 5) < 0.5)
  end subroutine
  pure subroutine orb(k, there, a)             ! lights come in ribbons between barriers
    integer, intent(in) :: k
    logical, intent(out) :: there
    real(r4), intent(out) :: a
    integer :: every, b
    every = max(9, 15 - level(k)); b = k / every
    there = k > 10 .and. mod(k, every) > 2 .and. mod(k, every) < every - 1 .and. luck(b, 7) < 0.8
    a = luck(b, 8) + 0.16 * sn(k * 0.045 * (1 + luck(b, 9)) + luck(b, 10))
  end subroutine
  pure function path(z) result(p)              ! where the middle of the tunnel goes
    real(r4), intent(in) :: z
    real(r4) :: p(2)
    p = [3.2 * sn(z * 0.0121) + 1.5 * sn(z * 0.0273 + 0.2), 2.7 * sn(z * 0.0153 + 0.4) + 1.2 * sn(z * 0.0331)]
  end function
  elemental real(r4) function wrap(a)          ! shortest way round, -0.5 to 0.5
    real(r4), intent(in) :: a
    wrap = a - floor(a + 0.5)
  end function
  subroutine burst(x, y, n, power)
    real(r4), intent(in) :: x, y, power
    integer, intent(in) :: n
    integer :: i
    real(r4) :: a, s
    do i = 1, n
      a = chance(); s = power * (0.3 + chance())
      spark(:, spark_n) = [x, y, s * cs(a), s * sn(a) - power * 0.3, 0.0, 0.5 + 0.5 * chance()]
      spark_n = mod(spark_n, 60) + 1
    end do
  end subroutine

  subroutine steer(dt)
    real(r4), intent(in) :: dt
    real(r4) :: want, d
    integer :: k, n, i
    real(r4) :: from(2), span, a
    logical :: there, hit
    if (touching) then                         ! drag to slide round the wall
      if (held) then
        want = (touch_x - last_x) * 0.0024
        angle = angle + want; spin_ = spin_ * 0.6 + 0.4 * want / max(dt, 0.005)
      end if
      last_x = touch_x; held = .true.
    else
      held = .false.; spin_ = spin_ * max(0.0, 1 - 9 * dt)
      if (key(75) .or. key(30)) spin_ = spin_ - dt * 5
      if (key(77) .or. key(32)) spin_ = spin_ + dt * 5
      spin_ = max(-0.75, min(0.75, spin_))
      angle = angle + spin_ * dt
    end if
    lean = lean + (max(-1.0, min(1.0, spin_ * 1.6)) - lean) * min(1.0, dt * 10)
    view = view + wrap(angle - view) * min(1.0, dt * 7)
    zone = level(int(dist / gap))
    want = 8 + 1.5 * min(zone, 8) + merge(9.0, 0.0, surge > 0)
    speed = speed + (want - speed) * min(1.0, dt * merge(2.5, 0.9, surge > 0))
    dist = dist + speed * dt; clock_ = clock_ + dt
    flash = max(0.0, flash - dt * 1.8); safe = max(0.0, safe - dt); surge = max(0.0, surge - dt)
    intensity = min(1.0, zone * 0.18 + merge(0.5, 0.0, surge > 0) + charge * 0.2)
    do while (last_ring < int(dist / gap))     ! every ring passed since the last frame
      last_ring = last_ring + 1; k = last_ring
      score = score + merge(4, 2, surge > 0)
      call orb(k, there, a)
      if (there .and. abs(wrap(a - angle)) < 0.085) then
        combo = combo + 1; score = score + 10 + min(combo, 40); call effect(1)
        call pen(255, 220, 120); call burst(w * 0.5, h * 0.74, 5, 90.0)
        if (surge <= 0) charge = charge + 0.045
        if (charge >= 1) then
          charge = 0; surge = 5; call effect(4); call say('SURGE')
        end if
      else if (there) then
        combo = 0
      end if
      call barrier(k, clock_, n, from, span)
      hit = .false.; d = 1
      do i = 1, n
        a = wrap(angle - from(i) - span / 2)
        if (abs(a) < span / 2 + 0.022) hit = .true.
        d = min(d, abs(a) - span / 2)
      end do
      if (hit .and. surge > 0) then
        score = score + 100; call effect(2); call say('SMASH +100'); call burst(w * 0.5, h * 0.62, 30, 260.0)
      else if (hit .and. safe <= 0) then
        hull = hull - 1; flash = 1; safe = 1.6; speed = speed * 0.45; combo = 0; call effect(2)
        call burst(w * 0.5, h * 0.72, 26, 190.0)
        if (hull <= 0) then
          running = .false.; over_at = clock_; best = max(best, score); intensity = 0
        end if
      else if (n > 0 .and. d < 0.06 .and. .not. hit) then
        score = score + 50; call effect(5); call say('CLOSE +50')
      end if
      if (mod(k, 160) == 0) call say('DEEPER')
    end do
  end subroutine
  subroutine say(text)
    character(*), intent(in) :: text
    message = text; bonus_at = clock_
  end subroutine

  subroutine racer_frame(t, dt)
    real(r4), intent(in) :: t, dt
    real(r4) :: o(2), d0(2), slope(2), c(2), z, p(2, 0:seg-1, 0:far+1), lamp_(0:seg-1, 0:far+1), thin(0:far+1), ca(3), cb(3), zoom, a, s, f, r, tone(3), deep(3)
    real(r4) :: from(2), span, q(2, 4), e, mid(2), at(3), wall(3), hot(3), cz, ax, ay
    integer :: i, j, k, k0, n, m, l, i2
    logical :: there
    integer, parameter :: look(3, 0:5) = reshape([30, 190, 215, 70, 110, 255, 170, 80, 240, 250, 80, 150, 250, 140, 60, 60, 220, 140], [3, 6])
    if (.not. running .and. (tapped .or. pressed(57) .or. pressed(28))) then
      if (over_at < 0) then
        call racer_open(); running = .true.; call effect(4); last_x = touch_x; call say('DIVE')
      else if (clock_ - over_at > 0.8) then
        call racer_open(); running = .true.; call effect(4); last_x = touch_x
      end if
    end if
    if (running) then
      call steer(dt)
    else
      clock_ = clock_ + dt; dist = dist + merge(4.0, 1.2, over_at < 0) * dt; last_ring = int(dist / gap)
      view = view + 0.02 * dt; angle = angle + 0.02 * dt; lean = 0.15 * sn(t * 0.1); flash = max(0.0, flash - dt)
    end if

    ! ----- colours for this depth
    f = dist / gap / 160; zone = int(f); f = smooth(0.85, 1.0, f - zone)
    tone = look(:, mod(zone, 6)) * (1 - f) + look(:, mod(zone + 1, 6)) * f
    if (surge > 0) tone = tone * 0.55 + [255.0, 190.0, 90.0] * (0.45 + 0.2 * sn(t * 4))
    deep = tone * 0.10 + [1.0, 5.0, 14.0]
    do j = 0, gh
      do i = 0, gw
        light(1:3, i, j) = deep
      end do
    end do
    zoom = 250 - 70 * smooth(8.0, 24.0, speed); mid = [w * 0.5, h * 0.50]
    k0 = int(dist / gap); o = path(dist); slope = (path(dist + 0.5) - path(dist - 0.5))
    c = path(dist + 14.0) - o - slope * 14
    a = view + 0.25; ax = cs(-a); ay = sn(-a)
    c = [c(1) * ax - c(2) * ay, c(1) * ay + c(2) * ax]
    call lamp(mid(1) + c(1) * zoom / 14, mid(2) - (c(2) + 0.30) * zoom / 14, 150.0, tone(1) * 0.85, tone(2) * 0.85, tone(3) * 0.85)
    call pour()

    ! ----- the tunnel wall: work out every corner, then paint from far to near
    do k = 0, far + 1
      z = (k0 + k) * gap - dist + 0.62
      d0 = path(dist + z - 0.62) - o - slope * (z - 0.62)
      d0 = [d0(1) * ax - d0(2) * ay, d0(1) * ay + d0(2) * ax]; d0(2) = d0(2) + 0.30
      z = max(z, 0.07)
      f = max(0.0, 1 - z / (far * gap)); thin(k) = f * f
      do j = 0, seg - 1
        a = real(j, r4) / seg - view - 0.25
        r = 1.0 + 0.10 * (luck(k0 + k, j + 20) - 0.5)
        p(:, j, k) = [mid(1) + (d0(1) + r * cs(a)) * zoom / z, mid(2) - (d0(2) + r * sn(a)) * zoom / z]
        e = max(0.0, 1 - z * 0.20); lamp_(j, k) = e * e * (0.30 + 0.70 * max(0.0, -sn(a)))   ! the headlights
      end do
    end do
    do k = far, 0, -1
      do j = 0, seg - 1
        i = mod(j + 1, seg)
        s = 0.13 + 0.50 * luck(k0 + k, j + 50)**2 + merge(0.16, 0.0, mod(j + (k0 + k) / 2, 2) == 0)
        ca = tone * s + [58.0, 104.0, 112.0] * lamp_(j, k) * (0.55 + s); ca = deep + (ca - deep) * thin(k)
        cb = tone * s + [58.0, 104.0, 112.0] * lamp_(j, k + 1) * (0.55 + s); cb = deep + (cb - deep) * thin(k + 1)
        call tri(p(:, j, k), p(:, i, k), p(:, j, k+1), ca, ca, cb)
        call tri(p(:, i, k), p(:, i, k+1), p(:, j, k+1), ca, cb, cb)
      end do
      l = k0 + k; z = l * gap - dist + 0.62
      if (z < 0.12) cycle
      f = max(0.0, 1 - z / (far * gap))
      call pen(int(tone(1) * 0.8 + 60), int(tone(2) * 0.8 + 60), int(tone(3) * 0.8 + 60))
      do j = 0, seg - 1, 3                     ! light strips along the wall
        call line(p(1, j, k), p(2, j, k), p(1, j, k+1), p(2, j, k+1), 190 * thin(k), 190 * thin(k + 1))
      end do
      do i = 0, 1                              ! small creatures clinging to the rock
        j = mod(mixed(l, 70 + i), seg); cz = zoom / z
        call glow(p(1, j, k), p(2, j, k), 0.075 * cz + 1, 200 * f * f * (0.5 + 0.5 * sn(clock_ * 0.7 + luck(l, 71 + i))))
      end do
      if (mod(l, 4) == 0) then                 ! glowing ribs that pulse with the music
        s = 255 * f * (0.60 + 0.40 * sn(clock_ * 2.2333 - l * 0.0625))
        call pen(int(tone(1) + 70), int(tone(2) + 70), int(tone(3) + 70))
        do j = 0, seg - 1
          i = mod(j + 1, seg)
          call line(p(1, j, k), p(2, j, k), p(1, i, k), p(2, i, k), s, s)
        end do
      end if
      d0 = path(dist + z - 0.62) - o - slope * (z - 0.62)
      d0 = [d0(1) * ax - d0(2) * ay, d0(1) * ay + d0(2) * ax]; d0(2) = d0(2) + 0.30
      call orb(l, there, a)
      if (there .and. l > last_ring) then
        a = a - view - 0.25; r = 0.74 + 0.03 * sn(clock_ + l * 0.1); cz = zoom / z
        call pen(330, 250, 120)
        call glow(mid(1) + (d0(1) + r * cs(a)) * cz, mid(2) - (d0(2) + r * sn(a)) * cz, 0.17 * cz + 1.5, 215 * f)
        call pen(600, 560, 430)
        call glow(mid(1) + (d0(1) + r * cs(a)) * cz, mid(2) - (d0(2) + r * sn(a)) * cz, 0.055 * cz + 1.0, 255 * f)
      end if
      call barrier(l, clock_, n, from, span)
      if (l <= last_ring .and. surge > 0) n = 0
      cz = zoom / z; m = max(3, int(span * 22))
      do i2 = 1, n                             ! coral barriers with hot edges
        hot = [255.0, 92.0, 60.0]; wall = [120.0, 22.0, 50.0]
        if (surge > 0) then
          hot = [255.0, 220.0, 150.0]; wall = [120.0, 80.0, 40.0]
        end if
        f = max(0.0, 1 - z / (far * gap)); f = min(1.0, f * f * 1.35)
        do j = 0, m - 1
          do i = 1, 2
            a = from(i2) + span * (j + i - 1) / m - view - 0.25
            r = 0.44 + 0.07 * luck(l, 90 + j + i) + 0.02 * sn(clock_ + j * 0.2)
            q(:, i) = [mid(1) + (d0(1) + 1.04 * cs(a)) * cz, mid(2) - (d0(2) + 1.04 * sn(a)) * cz]
            q(:, i + 2) = [mid(1) + (d0(1) + r * cs(a)) * cz, mid(2) - (d0(2) + r * sn(a)) * cz]
          end do
          s = 0.75 + 0.25 * mod(j, 2)
          call tri(q(:, 1), q(:, 2), q(:, 3), deep + (wall * s - deep) * f, deep + (wall * s - deep) * f, deep + (hot * s - deep) * f)
          call tri(q(:, 2), q(:, 4), q(:, 3), deep + (wall * s - deep) * f, deep + (hot * s - deep) * f, deep + (hot * s - deep) * f)
          call pen(400, 190, 130)
          call line(q(1, 3), q(2, 3), q(1, 4), q(2, 4), 255 * f, 255 * f)
        end do
      end do
    end do

    ! ----- speed lines, the submarine, sparks
    if (speed > 9 .or. surge > 0) then
      call pen(190, 235, 255); s = min(1.0, (speed - 8) / 16)
      do i = 1, 22
        a = luck(i, 5) + 0.02 * i; f = clock_ * (1.6 + luck(i, 6)) + luck(i, 7); f = f - floor(f); r = 70 + 330 * f * f
        call line(mid(1) + r * cs(a), mid(2) + r * sn(a), mid(1) + (r + 14 + 70 * s * f) * cs(a), mid(2) + (r + 14 + 70 * s * f) * sn(a), &
          0.0, 210 * s * f)
      end do
    end if
    a = wrap(angle - view); at = [0.66 * sn(a), 0.30 - 0.66 * cs(a), 1.02]
    e = 1
    if (safe > 0 .and. mod(int(clock_ * 14), 2) == 0) e = 0.35
    if (over_at < 0 .or. clock_ - over_at < 0.15) then
      q(:, 1) = [mid(1) + at(1) * zoom / at(3), mid(2) - at(2) * zoom / at(3)]
      call pen(120, 235, 255)
      if (surge > 0) call pen(400, 260, 120)
      do i = -1, 1, 2                          ! engine glow
        r = 26 + 10 * sn(clock_ * 9 + i * 0.2) + merge(26.0, 0.0, surge > 0)
        call glow(q(1, 1) + i * 25.0 * cs(lean * 0.07), q(2, 1) + 6 + i * 25 * sn(lean * 0.10), r, 165 * e)
      end do
      call draw_sub(at, lean, zoom, mid, e, deep)
      call pen(330, 420, 460)
      if (surge > 0) call pen(600, 470, 330)
      do i = -1, 1, 2
        call glow(q(1, 1) + i * 25.0 * cs(lean * 0.07), q(2, 1) + 6 + i * 25 * sn(lean * 0.10), 8 + 3 * sn(clock_ * 11), 230 * e)
      end do
    end if
    call pen(430, 330, 190)
    do i = 1, 60
      if (spark(6, i) <= 0) cycle
      spark(1:2, i) = spark(1:2, i) + spark(3:4, i) * dt; spark(4, i) = spark(4, i) + 160 * dt; spark(6, i) = spark(6, i) - dt
      call glow(spark(1, i), spark(2, i), 3.5, 255 * min(1.0, spark(6, i) * 2))
    end do
    if (flash > 0) then
      k = int(120 * flash * flash)
      do j = 0, ph - 1
        px(:, j) = add(px(:, j), ishft(k, 16) + ishft(k / 5, 8))
      end do
    end if
    call instruments()
  end subroutine
  subroutine draw_sub(at, tilt, zoom, mid, e, fog)
    real(r4), intent(in) :: at(3), tilt, zoom, mid(2), e, fog(3)
    type(mesh), save :: m
    logical, save :: made = .false.
    if (.not. made) then                       ! a smaller copy for the game
      call copy(sub, m, 0.23_r4); made = .true.
    end if
    call draw(m, turn(tilt * 0.05, -0.035, -tilt * 0.09), at, zoom, mid, [-0.35, 0.72, -0.60], &
      [1.05, 1.02, 0.98] * e, [0.26, 0.38, 0.52] * e, fog, 0.02)
  end subroutine

  subroutine instruments()
    integer :: i, s
    real(r4) :: f
    call pen(170, 240, 255)
    call small('SCORE', 14, 38, 170, 0); call small('KNOTS', w - 14, 38, 170, 2)
    call pen(235, 252, 255)
    call title(digits(score, 6), 13, 50, 235, 0); call title(digits(int(speed * 6), 3), w - 13, 50, 235, 2)
    do i = 1, 3                                ! hull lights
      call pen(110, 255, 200)
      if (hull == 1) call pen(400, 90, 70)
      call glow(14.0 + 16 * (i - 1) + 5, 104.0, 7.0, merge(255.0, 34.0, i <= hull))
    end do
    call pen(400, 290, 120)                    ! surge gauge
    f = charge
    if (surge > 0) f = surge / 5
    call line(60.0, h - 22.0, w - 60.0, h - 22.0, 60.0, 60.0); call line(60.0, h - 18.0, w - 60.0, h - 18.0, 60.0, 60.0)
    do i = 0, 3
      if (f > 0.01) call line(60.0, h - 21.5 + i, 60.0 + (w - 120) * f, h - 21.5 + i, 140.0, 255.0)
    end do
    call small('SURGE', w / 2, h - 40, 170, 1)
    if (clock_ - bonus_at < 0.9 .and. bonus_at >= 0) then
      s = int(255 * (1 - (clock_ - bonus_at) / 0.9))
      call pen(400, 330, 200); call title(message(:len_(message)), w / 2, 150 - int(26 * (clock_ - bonus_at)), s, 1)
    end if
    if (running) return
    if (over_at < 0) then
      call pen(235, 252, 255); call title('RACER', w / 2, 128, 255, 1)
      call pen(170, 240, 255)
      call small('Drag left and right to ride round the tunnel', w / 2, 178, 235, 1)
      call small('Dodge the coral, collect the lights', w / 2, 196, 235, 1)
      call pen(400, 330, 200); call small('TAP TO LAUNCH', w / 2, 226, 200 + int(55 * sn(clock_ * 0.8)), 1)
    else
      call shade(30, 150, w - 60, 156, 90)
      call pen(150, 235, 255); call frame(30, 150, w - 60, 156, 200.0)
      call pen(255, 235, 215); call title('CRUSHED', w / 2, 160, 255, 1)
      call pen(170, 240, 255); call small('Score ' // digits(score, 6), w / 2, 212, 240, 1)
      call small('Best ' // digits(best, 6), w / 2, 232, 200, 1)
      if (clock_ - over_at > 0.8) then
        call pen(400, 330, 200); call small('TAP TO DIVE AGAIN', w / 2, 270, 190 + int(60 * sn(clock_ * 0.8)), 1)
      end if
    end if
  end subroutine
  pure integer function len_(s)                ! length without trailing blanks
    character(*), intent(in) :: s
    integer :: i
    len_ = 1
    do i = 1, len(s)
      if (iachar(s(i:i)) /= 32) len_ = i
    end do
  end function
end module
