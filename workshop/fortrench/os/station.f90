! FORTRENCH - the operating system's main program: start-up, the home screen, and switching between programs.
module station
  use art
  use ocean
  use sound
  use machine
  use racer
  use bard, only: bard_start, bard_open, bard_frame, brain_size
  use film
  implicit none
  integer, parameter :: at_home = 0, in_racer = 1, in_bard = 2, in_film = 3
  integer, parameter :: hole_x(3) = [58, 160, 262], hole_y = 380, hole_r = 42
  integer :: place = at_home, going = -1, frames = 0
  real(r8) :: before = 0, mark = 0, work = 0
  logical :: fast = .false.
  real(r4) :: fade = 0, opened = 0             ! fade: 0 is black, 1 is fully lit
  integer :: begin_at = 0
  integer, parameter :: hp = hole_r * ss
  integer, save :: disc_a(-hp:hp, -hp:hp), disc_r(-hp:hp, -hp:hp)
contains
  ! ---------- start-up: each line appears when that step has really happened ----------
  subroutine start_up(info)
    integer(i4), intent(in) :: info
    integer :: i, j, y
    real(r4) :: a, best
    call machine_start(info)
    call open_screen(pw, ph)
    call art_start()
    px = rgb(1, 5, 14); y = 92
    call pen(235, 252, 255); call title('FORTRENCH', w / 2, 36, 255, 1)
    call pen(120, 225, 245)
    call mono('An operating system in Fortran', 55, y, 230); y = y + 28
    call line_out(y, 'processor', cpu_name(1:26))
    if (ticks_per_second > 0) call line_out(y, 'speed', digits(int(ticks_per_second / 1e6_r8), places(int(ticks_per_second / 1e6_r8))) // ' MHz, measured')
    call line_out(y, 'memory', digits(memory_mb, places(memory_mb)) // ' MB')
    call line_out(y, 'screen', digits(pw, 3) // ' x ' // digits(ph, 3) // ' pixels')
    call ocean_start()
    call line_out(y, 'ocean', digits(sub%nt + whale%nt + base%nt, 4) // ' triangles shaped')
    call sound_start()
    if (has_card) then
      call line_out(y, 'sound', card_name)
    else
      call line_out(y, 'sound', 'no card found')
    end if
    call bard_start()
    call line_out(y, 'brain', digits(brain_size / 1000, 3) // ',' // digits(mod(brain_size, 1000), 3) // ' weights unpacked')
    do j = -hp, hp                             ! angle and distance for every pixel of a porthole
      do i = -hp, hp
        a = sqrt(real(i * i + j * j, r4)); disc_r(i, j) = int(a * 16 / ss)
        a = atan_(real(j, r4), real(i, r4)); disc_a(i, j) = int(a * 256)
      end do
    end do
    best = real(seconds(), r4)
    call line_out(y, 'ready in', digits(int(best * 1000), places(int(best * 1000))) // ' ms')
    y = y + 14; call pen(255, 200, 110)
    call mono('No C. No assembly file. No library.', 38, y, 240); call present()
    y = y + 34
    call log('ready'); call log(digits(int(best * 1000), 4))
    begin_at = y
  end subroutine
  subroutine warm_up(y)                        ! run every program unseen, so an emulator has them ready at full speed
    integer, intent(in) :: y
    real(r8) :: begin, k
    integer :: n, x
    real(r4), parameter :: scenes(0:6) = [6.0, 15.0, 27.0, 47.0, 53.0, 62.0, 40.0]
    begin = seconds(); n = 0
    call racer_open(); call film_open(); call bard_open()
    do
      k = (seconds() - begin) / 2.6_r8
      if (k >= 1) exit
      select case (mod(n, 4))
      case (0); call home_frame(20 + n * 0.03, 0.0)
      case (1); call racer_frame(n * 0.03, 0.0)
      case (2); at = scenes(mod(n / 4, 7)); call film_frame(at, 0.0)
      case (3); call bard_frame(n * 0.03, 0.0)
      end select
      n = n + 1
      do x = 30, 30 + int(260 * k)
        screen(x, y:y+2) = rgb(80, 200, 225)
      end do
    end do
    at = 0; place = at_home; going = -1; call play(home_tune)
  end subroutine
  subroutine line_out(y, name, value)
    integer, intent(inout) :: y
    character(*), intent(in) :: name, value
    call pen(80, 160, 190); call mono(name, 30, y, 230)
    call pen(190, 245, 255); call mono(value, 104, y, 240)
    y = y + 18
    call present()
  end subroutine
  real(r4) function atan_(y, x) result(a)      ! angle in turns
    real(r4), intent(in) :: y, x
    real(r4) :: q
    q = min(abs(x), abs(y)) / max(1e-6_r4, abs(x), abs(y))
    a = q * q
    a = 0.1591549 * q * (0.9998660 + a * (-0.3302995 + a * (0.1801410 + a * (-0.0851330 + a * 0.0208351))))
    if (abs(y) > abs(x)) a = 0.25 - a
    if (x < 0) a = 0.5 - a
    if (y < 0) a = 1 - a
  end function

  ! ---------- the home screen: a window onto the deep, and three portholes ----------
  subroutine home_frame(t, dt)
    real(r4), intent(in) :: t, dt
    integer :: i, hh, mm, ss
    real(r4) :: x, a, y
    call water(t, 0.10, 0.62 + 0.05 * sn(t * 0.011), 0.62)
    call lamp(92 + 26 * sn(t * 0.017), 232 + 12 * sn(t * 0.031), 120.0, 70.0, 26.0, 105.0)
    call lamp(236 + 20 * sn(t * 0.013 + 0.3), 170 + 12 * sn(t * 0.023), 90.0, 20.0, 70.0, 62.0)
    call pour()
    a = t / 70 + 0.15; a = a - floor(a)        ! the whale goes by every 70 seconds
    if (a < 0.42) then
      x = (a / 0.42 - 0.5) * 15
      call show_whale(t * 0.33, [x, 0.75 + 0.4 * sn(a), 7.2], 0.25, 0.01, 0.0, 330.0, [160.0, 240.0], &
        [0.55, 0.72, 0.80], [0.20, 0.34, 0.46], [6.0, 60.0, 92.0], 0.085)
    end if
    call specks(t, 0.0, -t * 0.012, 165.0)
    call school(214.0, 300.0, 120.0, t, 34, 6.5, [120.0, 190.0, 205.0])
    x = 160 + 60 * sn(t * 0.021); y = 262 + 9 * sn(t * 0.05)   ! the submarine idles past
    a = 0.25 - 0.10 * cs(t * 0.021)
    call pen(200, 245, 255); call glow(x, y, 60.0, 40.0)
    call draw(sub, turn(a, -0.01 + 0.01 * sn(t * 0.04), 0.012 * sn(t * 0.06)), [(x - 160) / 60, (240 - y) / 60, 5.0], 300.0, [160.0, 240.0], &
      [-0.25, 0.90, -0.35], [1.0, 1.0, 1.0], [0.26, 0.42, 0.52], [6.0, 60.0, 92.0], 0.035)
    call jelly(236 + 20 * sn(t * 0.013 + 0.3), 166 + 12 * sn(t * 0.023), 25.0, t * 0.42 + 0.4, 70, 205, 215, 150.0)
    call jelly(92 + 26 * sn(t * 0.017), 214 + 12 * sn(t * 0.031), 46.0, t * 0.33, 190, 90, 235, 205.0)
    call pen(235, 252, 255); call title('FORTRENCH', w / 2, 40, 245, 1)
    call pen(170, 240, 255)
    call clock(hh, mm, ss)
    call small('10,935 m down', 14, 14, 200, 0)
    call small(digits(hh, 2) // ':' // digits(mm, 2) // ':' // digits(ss, 2) // ' UTC', w - 14, 14, 200, 2)
    call shade(0, 326, w, h - 326, 150)
    do i = 1, 3
      call porthole(i, t)
    end do
    call pen(235, 252, 255)
    call small('RACER', hole_x(1), 430, 255, 1); call small('BARD', hole_x(2), 430, 255, 1); call small('FILM', hole_x(3), 430, 255, 1)
    call pen(150, 215, 235)
    call small('drive', hole_x(1), 446, 220, 1); call small('an AI that writes', hole_x(2), 446, 220, 1); call small('watch', hole_x(3), 446, 220, 1)
    if (tapped .and. going < 0) then
      do i = 1, 3
        if ((touch_x - hole_x(i))**2 + (touch_y - hole_y)**2 < 58**2) call go(i)
      end do
    end if
    if (pressed(2)) call go(1)
    if (pressed(3)) call go(2)
    if (pressed(4)) call go(3)
  end subroutine
  subroutine porthole(n, t)                    ! 1: a tunnel, 2: burning letters, 3: something looking at you
    integer, intent(in) :: n
    real(r4), intent(in) :: t
    integer :: i, j, a, r, c, x, y, k, ex, ey, q, m
    real(r4) :: f, s
    character(9), parameter :: words(4) = ['To be, or', 'not to be', 'that is t', 'he quest ']
    x = hole_x(n); y = hole_y; k = int(t * 60)
    ex = 0; ey = 0
    if (n == 3) then                           ! the eye follows your finger
      ex = int(9 * sn(t * 0.05) * sn(t * 0.13)); ey = int(4 * sn(t * 0.09))
      if (touching) then
        ex = max(-11, min(11, (touch_x - x) / 14)); ey = max(-9, min(9, (touch_y - y) / 20))
      end if
    end if
    ex = ex * ss; ey = ey * ss
    do j = -hp, hp
      do i = -hp, hp
        r = disc_r(i, j); a = disc_a(i, j)
        if (r > hole_r * 16) cycle
        if (r > 36 * 16) then                  ! brass ring, lit from the upper left
          f = 0.42 + 0.40 * cs(a / 256.0 - 0.62) + 0.18 * cs(a / 128.0 - 0.1)
          s = (r / 16.0 - 39) / 3; f = f * (1 - 0.55 * s * s) + 0.08
          if (iand(a + 16, 31) < 4 .and. abs(s) < 0.45) f = f * 1.5
          c = rgb(int(236 * f), int(190 * f), int(122 * f))
        else if (n == 1) then
          q = 9000 / (r + 24) + k; m = iand(ishft(a, -4) + ishft(q, -4), 1)
          f = min(1.0, r / 480.0) * (0.35 + 0.65 * m) * (1.0 + 0.8 * merge(1, 0, iand(q, 31) < 5))
          c = rgb(int(40 * f + 70 * f * m), int(190 * f + 6), int(235 * f + 14))
        else if (n == 2) then
          f = max(0.0, 1 - r / 620.0); c = rgb(int(66 * f + 8), int(34 * f + 5), int(10 * f + 8))
        else
          q = disc_r(max(-hp, min(hp, i - ex)), max(-hp, min(hp, j - ey)))
          a = disc_a(max(-hp, min(hp, i - ex)), max(-hp, min(hp, j - ey)))
          if (q < 145) then
            c = rgb(0, 2, 5)
          else if (q < 420) then
            f = 0.45 + 0.75 * noise1(iand(a, 255)) * (1 - (q - 145) / 400.0) + 0.5 * max(0.0, 1 - abs(q - 170) / 40.0)
            c = rgb(int(245 * f), int(150 * f), int(30 * f))
          else
            f = max(0.0, 1 - (q - 420) / 230.0); c = rgb(int(30 * f + 3), int(52 * f + 7), int(60 * f + 12))
          end if
        end if
        px(x * ss + i, y * ss + j) = c
      end do
    end do
    if (n == 2) then
      call pen(420, 250, 90)
      do i = 1, 4
        call mono(words(i), x - 31, y - 25 + (i - 1) * 13, 130 + int(110 * sn(t * 0.4 - i * 0.2)))
      end do
      f = t * 0.35; f = f - floor(f)
      call glow(x - 28 + 58 * f, y - 19 + 13.0 * mod(int(t * 0.35), 4), 9.0, 220.0)
    end if
    if (n == 3) then
      call pen(255, 255, 255); call glow(x + ex / ss - 7.0, y + ey / ss - 8.0, 6.0, 230.0)
    end if
    call pen(180, 235, 255); call glow(x - 15.0, y - 20.0, 17.0, 60.0)   ! reflection in the glass
    if (touching .and. (touch_x - x)**2 + (touch_y - y)**2 < 58**2) then
      call pen(255, 235, 180); call glow(real(x, r4), real(y, r4), 60.0, 110.0)
    end if
  end subroutine

  ! ---------- moving between programs ----------
  subroutine go(where_)
    integer, intent(in) :: where_
    if (going >= 0) return
    going = where_; call effect(3)
  end subroutine
  subroutine arrive()
    place = going; going = -1; opened = 0
    select case (place)
    case (at_home); call play(home_tune); sea = 0.5; intensity = 0
    case (in_racer); call racer_open()
    case (in_bard); call bard_open()
    case (in_film); call film_open()
    end select
  end subroutine
  subroutine back_button(t)
    real(r4), intent(in) :: t
    if (place == in_film .and. opened > 4 .and. .not. touching) then
      if (.not. film_touched(t)) return
    end if
    call shade(8, 8, 62, 24, 150)
    call pen(170, 240, 255); call frame(8, 8, 62, 24, 150.0)
    call line(24.0, 15.0, 18.0, 20.0, 240.0, 240.0); call line(18.0, 20.0, 24.0, 25.0, 240.0, 240.0)
    call small('Home', 30, 13, 240, 0)
  end subroutine
  subroutine dim()                             ! fade through black
    integer :: j, k
    if (fade >= 1) return
    k = int(256 * smooth(0.0, 1.0, fade))
    do j = 0, ph - 1
      px(:, j) = ior(iand(ishft(iand(px(:, j), rb) * k, -8), rb), iand(ishft(iand(px(:, j), gg) * k, -8), gg))
    end do
  end subroutine

  subroutine one_frame()                       ! read the controls, move everything on, draw it, play it
    real(r8) :: now
    real(r4) :: t, dt
    now = seconds(); dt = real(max(0.0_r8, min(0.1_r8, now - before)), r4); before = now; t = real(now, r4)
    call read_input()
    opened = opened + dt
    if (going >= 0) then
      fade = fade - dt * 4
      if (fade <= 0) call arrive()
    else
      fade = min(1.0, fade + dt * 2.5)
    end if
    if (place /= at_home) then
      if (pressed(1)) call go(at_home)
      if (tapped .and. touch_x < 84 .and. touch_y < 42) then
        call go(at_home); tapped = .false.
      end if
    end if
    select case (place)
    case (at_home); call home_frame(t, dt)
    case (in_racer); call racer_frame(t, dt)
    case (in_bard); call bard_frame(t, dt)
    case (in_film); call film_frame(t, dt)
    end select
    if (place /= at_home) call back_button(t)
    call dim()
    call sound_tick(film_time())
    call present()
    work = work + seconds() - now; frames = frames + 1
    if (now - mark > 1) then                   ! once a second, report how hard the machine is working
      call log('fps ' // digits(int(frames / (now - mark) + 0.5), 2) // ' place ' // digits(place, 1) // ' draw ' // &
        digits(int(work / frames * 1e6_r8), 6) // ' us')
      fast = work / frames < merge(0.0135_r8, 0.0115_r8, fast)
      mark = now; work = 0; frames = 0
    end if
  end subroutine
end module
