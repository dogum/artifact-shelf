! FORTRENCH - sound. Composes and synthesises all the music.
! Every note is worked out sample by sample: there are no recordings.
module sound
  use machine
  use gpt, only: expo
  use art, only: sn, chance, drift, smooth
  implicit none
  integer, parameter :: rate = 22050, ring_n = 8192, voices = 26, echo_n = 16384
  integer, parameter :: quiet = 0, home_tune = 1, race_tune = 2, film_tune = 3, bard_tune = 4
  integer, parameter :: sine = 0, saw = 1, warm = 2, bell = 3, reed = 4, hiss = 5
  integer(2), pointer :: tape(:, :)            ! the card plays this memory in a loop
  logical :: has_card = .false.
  type voice
    real(r4) :: at = 0, step = 0, glide = 1, amp = 0, rise = 0, peak = 0, fall = 1, left = 0, right = 0
    real(r4) :: low = 0, cut = 1, cut_fall = 1, wobble = 0, hold = 0
    integer :: shape = 0
    logical :: on = .false.
  end type
  type(voice), save :: v(voices)
  real(r4), save :: wave(0:1024, 0:4), echo(2, 0:echo_n-1), rumble(2)
  integer :: head = 0, echo_at = 0, tune = 0, beat = 0, due = 0, next_voice = 1, newest = 1
  real(r4) :: volume = 0, intensity = 0, sea = 0.5
contains
  subroutine sound_start()
    integer :: i, k
    real(r4) :: a
    do i = 0, 1024                             ! one cycle of each tone, built from sine waves
      a = i / 1024.0; wave(i, :) = 0
      wave(i, sine) = sn(a)
      do k = 1, 14
        wave(i, saw) = wave(i, saw) + sn(a * k) / k * 0.55
      end do
      wave(i, warm) = sn(a) * 0.8 + sn(a * 2) * 0.22 + sn(a * 3) * 0.12
      wave(i, bell) = sn(a) * 0.6 + sn(a * 3) * 0.22 + sn(a * 7) * 0.12 + sn(a * 11) * 0.06
      wave(i, reed) = sn(a) * 0.6 + sn(a * 2) * 0.32 + sn(a * 3) * 0.25 + sn(a * 4) * 0.13 + sn(a * 5) * 0.1 + sn(a * 7) * 0.05
    end do
    echo = 0
    call card_open(rate, ring_n, tape, has_card)
  end subroutine

  subroutine play(which)
    integer, intent(in) :: which
    if (which == tune) return
    tune = which; beat = 0; due = 0
    v(:)%hold = 0
  end subroutine
  subroutine note(shape, pitch, amp, attack, hold, fade, pan, cut, cut_time)
    ! pitch is a piano key number (60 is middle C); times are in seconds
    integer, intent(in) :: shape
    real(r4), intent(in) :: pitch, amp, attack, hold, fade, pan, cut, cut_time
    integer :: i, k
    k = 0
    do i = 1, voices
      if (.not. v(i)%on) k = i
    end do
    if (k == 0) then                           ! all busy: take them in turn
      k = next_voice; next_voice = mod(next_voice, voices) + 1
    end if
    newest = k
    v(k)%shape = shape; v(k)%on = .true.; v(k)%at = 0; v(k)%amp = 0; v(k)%low = 0; v(k)%glide = 1; v(k)%wobble = 0
    v(k)%step = 440 * expo((pitch - 69) * 0.0577622650_r4) * 1024 / rate
    v(k)%peak = amp; v(k)%rise = amp / max(1.0_r4, attack * rate); v(k)%fall = expo(-4.6_r4 / max(1.0_r4, fade * rate))
    v(k)%hold = (attack + hold) * rate; v(k)%left = 1 - max(0.0_r4, pan); v(k)%right = 1 + min(0.0_r4, pan)
    v(k)%cut = cut; v(k)%cut_fall = expo(-2.3_r4 / max(1.0_r4, cut_time * rate))
  end subroutine
  subroutine slide(factor, wobble)             ! bend the newest note
    real(r4), intent(in) :: factor, wobble
    v(newest)%glide = factor; v(newest)%wobble = wobble
  end subroutine

  subroutine sound_tick(t)                     ! called every frame: keep 0.13 seconds of sound ready
    real(r4), intent(in) :: t                  ! film time, to keep the score in step with the picture
    integer :: p, lead
    if (.not. has_card) return
    p = card_position(ring_n); lead = iand(head - p, ring_n - 1)
    if (lead > ring_n / 2) then                ! fell behind: skip ahead
      head = iand(p + 300, ring_n - 1); lead = 300
    end if
    if (tune == film_tune) then
      do while (beat * tempo() < int((t - 0.35) * rate))
        beat = beat + 1; due = 0
      end do
    end if
    lead = 2900 - lead
    do while (lead > 0)
      call mix(min(lead, 128)); lead = lead - 128
    end do
  end subroutine
  integer function tempo()                     ! samples per step
    select case (tune)
    case (race_tune); tempo = rate * 60 / 134 / 4
    case (film_tune); tempo = rate / 4
    case (bard_tune); tempo = rate * 60 / 100 / 4
    case default; tempo = rate / 4
    end select
  end function

  subroutine mix(n)
    integer, intent(in) :: n
    real(r4) :: s(2, 128), x, f, e(2), a, st
    integer :: i, k, j
    if (tune /= quiet) then
      due = due - n
      if (due <= 0) then
        call compose(beat); beat = beat + 1; due = due + tempo()
      end if
    end if
    do i = 1, n                                ! the sea itself: slow filtered noise
      x = chance() - 0.5
      rumble(1) = rumble(1) + 0.018 * (x - rumble(1)); rumble(2) = rumble(2) + 0.05 * (rumble(1) - rumble(2))
      s(:, i) = rumble(2) * sea * 5
    end do
    do k = 1, voices
      if (.not. v(k)%on) cycle
      st = v(k)%step * (1 + v(k)%wobble * sn(v(k)%hold * 0.00023))
      do i = 1, n
        if (v(k)%hold > 0) then
          v(k)%hold = v(k)%hold - 1; v(k)%amp = min(v(k)%peak, v(k)%amp + v(k)%rise)
        else
          v(k)%amp = v(k)%amp * v(k)%fall
        end if
        if (v(k)%shape == hiss) then
          x = 2 * chance() - 1
        else
          j = int(v(k)%at); f = v(k)%at - j
          x = wave(j, v(k)%shape) * (1 - f) + wave(j + 1, v(k)%shape) * f
          v(k)%at = v(k)%at + st
          if (v(k)%at >= 1024) v(k)%at = v(k)%at - 1024 * int(v(k)%at / 1024)
        end if
        v(k)%low = v(k)%low + v(k)%cut * (x - v(k)%low)
        x = v(k)%low * v(k)%amp
        s(1, i) = s(1, i) + x * v(k)%left; s(2, i) = s(2, i) + x * v(k)%right
      end do
      a = expo(0.0_r4)
      do i = 1, n
        a = a * v(k)%cut_fall
      end do
      v(k)%cut = max(0.02_r4, v(k)%cut * a); v(k)%step = min(400.0_r4, v(k)%step * (1 + (v(k)%glide - 1) * n))
      if (v(k)%hold <= 0 .and. v(k)%amp < 0.0004) v(k)%on = .false.
    end do
    volume = min(1.0_r4, volume + 0.01)
    do i = 1, n                                ! echoes that cross from ear to ear, like a cave
      e = echo(:, iand(echo_at - 7717, echo_n - 1)) * 0.40 + echo(:, iand(echo_at - 11027, echo_n - 1)) * 0.24
      echo(1, echo_at) = s(1, i) * 0.62 + e(2) * 0.92; echo(2, echo_at) = s(2, i) * 0.62 + e(1) * 0.92
      echo_at = iand(echo_at + 1, echo_n - 1)
      e = (s(:, i) + e) * volume
      e = e / (1 + abs(e) * 0.55)              ! soft limit instead of clipping
      tape(:, head + 1) = int(max(-1.0_r4, min(1.0_r4, e)) * 32000, 2)
      head = iand(head + 1, ring_n - 1)
    end do
  end subroutine

  ! ---------- instruments ----------
  subroutine pad(p, amp, long)
    real(r4), intent(in) :: p, amp, long
    call note(saw, p - 0.06, amp, long * 0.35, long * 0.4, long * 0.8, -0.6, 0.17, long * 3)
    call note(saw, p + 0.07, amp, long * 0.4, long * 0.4, long * 0.8, 0.6, 0.15, long * 3)
  end subroutine
  subroutine kick(amp)
    real(r4), intent(in) :: amp
    call note(sine, 57.0, amp, 0.001, 0.03, 0.22, 0.0, 1.0, 9.0); call slide(0.99960, 0.0)
  end subroutine
  subroutine tick_(amp, long)
    real(r4), intent(in) :: amp, long
    call note(hiss, 60.0, amp, 0.0005, 0.0, long, 0.3, 0.95, 9.0)
  end subroutine
  subroutine ping()                            ! sonar
    call note(sine, 88.0, 0.16, 0.002, 0.05, 1.6, 0.0, 1.0, 9.0)
    call note(sine, 88.05, 0.10, 0.002, 0.05, 2.2, 0.5, 1.0, 9.0)
  end subroutine
  subroutine song(p, amp)                      ! whale song
    real(r4), intent(in) :: p, amp
    call note(warm, p, amp, 0.5, 1.2, 1.4, -0.2, 0.25, 9.0); call slide(1.0000045, 0.018)
  end subroutine
  subroutine effect(k)                         ! 1 collect, 2 crash, 3 button, 4 boost, 5 near miss
    integer, intent(in) :: k
    select case (k)
    case (1)
      call note(bell, 76.0 + 12 * min(1.0_r4, intensity), 0.20, 0.001, 0.02, 0.35, 0.0, 1.0, 9.0)
      call note(sine, 88.0, 0.10, 0.001, 0.02, 0.5, 0.0, 1.0, 9.0)
    case (2)
      call note(hiss, 60.0, 0.75, 0.001, 0.06, 0.7, 0.0, 0.5, 0.3)
      call note(sine, 45.0, 0.8, 0.001, 0.1, 0.8, 0.0, 1.0, 9.0); call slide(0.99990, 0.0)
    case (3)
      call note(sine, 81.0, 0.16, 0.001, 0.02, 0.18, 0.0, 1.0, 9.0)
      call note(warm, 69.0, 0.12, 0.001, 0.02, 0.3, 0.0, 1.0, 9.0)
    case (4)
      call note(saw, 52.0, 0.30, 0.02, 0.15, 0.5, 0.0, 0.4, 0.5); call slide(1.00011, 0.0)
      call note(hiss, 60.0, 0.24, 0.05, 0.1, 0.6, 0.0, 0.3, 0.6)
    case (5)
      call note(hiss, 60.0, 0.15, 0.03, 0.03, 0.2, 0.0, 0.25, 0.3)
    end select
  end subroutine

  ! ---------- the composer ----------
  subroutine compose(k)
    integer, intent(in) :: k
    integer, parameter :: penta(0:9) = [64, 67, 69, 71, 74, 76, 79, 81, 83, 86]
    integer, parameter :: roots(0:3) = [40, 36, 43, 38], dark(0:3) = [40, 36, 45, 35]
    integer, parameter :: arp(0:7) = [0, 7, 12, 15, 19, 15, 12, 7], major(0:7) = [0, 7, 12, 16, 19, 16, 12, 7]
    integer, parameter :: lute(0:7) = [0, 7, 10, 12, 15, 17, 19, 22], falling(0:3) = [19, 16, 12, 7]
    integer, parameter :: chords(0:8) = [45, 41, 36, 43, 45, 41, 38, 40, 40]
    integer :: b, r, i, s
    real(r4) :: a, p
    select case (tune)
    case (home_tune)                           ! slow and drifting, four steps a second
      b = mod(k, 128); r = roots(b / 32)
      if (mod(b, 32) == 0) then
        call pad(real(r, r4), 0.17, 8.0); call pad(r + 7.0_r4, 0.11, 8.0); call pad(r + 14.0_r4 + mod(r, 2), 0.08, 8.0)
        call note(warm, r + 0.0_r4, 0.17, 1.5, 4.0, 4.0, 0.0, 0.5, 9.0)
      end if
      if (chance() < 0.17) then
        p = penta(int(chance() * 9.99))
        call note(bell, p, 0.075 + 0.06 * chance(), 0.004, 0.02, 2.2, chance() * 1.6 - 0.8, 1.0, 9.0)
      end if
      if (mod(k, 56) == 20) call ping()
      if (mod(k, 172) == 90) call song(52.0_r4, 0.13)
    case (race_tune)                           ! 134 beats a minute
      b = mod(k, 64); r = dark(b / 16); s = mod(k, 16)
      if (mod(s, 4) == 0) call kick(0.72)
      if (mod(s, 4) == 2) call tick_(0.13 + 0.08 * intensity, 0.05)
      if (intensity > 0.25 .and. mod(s, 2) == 1) call tick_(0.05, 0.025)
      if (mod(s, 8) == 4) then
        call note(hiss, 60.0, 0.24, 0.001, 0.01, 0.16, -0.1, 0.6, 9.0)
      end if
      if (mod(s, 4) /= 0) call note(saw, r - 12.0_r4 + merge(12, 0, s == 7 .or. s == 14), 0.34, 0.002, 0.05, 0.10, 0.0, &
        0.16 + 0.22 * intensity, 0.18)
      i = merge(major(mod(k, 8)), arp(mod(k, 8)), r == 36)
      call note(saw, r + 24.0_r4 + i, 0.075 + 0.05 * intensity, 0.002, 0.03, 0.20, 0.7 * sn(k / 16.0), 0.30 + 0.45 * intensity, 0.2)
      if (b == 0 .or. b == 32) then
        call pad(r + 12.0_r4, 0.10, 3.4); call pad(r + 19.0_r4, 0.08, 3.4)
      end if
      if (mod(k, 128) >= 64 .and. (s == 0 .or. s == 6 .or. s == 10)) &
        call note(bell, r + 36.0_r4 + merge(3, 0, s == 6) + merge(7, 0, s == 10), 0.10, 0.002, 0.05, 0.7, -0.3, 1.0, 9.0)
    case (bard_tune)                           ! a lute, in three-four time
      b = mod(k, 96); s = mod(k, 12)
      r = roots(b / 24) + merge(-2, 0, b / 24 == 2)
      if (s == 0) then
        call note(reed, r + 5.0_r4 + 5, 0.20, 0.003, 0.02, 1.8, -0.2, 0.35, 0.8)
        call note(warm, r + 10.0_r4, 0.10, 0.5, 1.0, 1.5, 0.0, 0.4, 9.0)
      end if
      if (mod(s, 2) == 0 .and. s > 0 .or. chance() < 0.16) then
        p = lute(mod(b * 5 + s * 3 + b / 24, 8)) + r + 22
        call note(reed, p, 0.085, 0.002, 0.01, 0.9, 0.5 * sn(k * 0.13), 0.55, 0.35)
      end if
      if (s == 8 .and. chance() < 0.6) call note(reed, r + 41.0_r4, 0.06, 0.002, 0.01, 1.2, 0.4, 0.5, 0.4)
    case (film_tune)                           ! the score of "Descent": four steps a second, cued to the picture
      a = k * 0.25
      if (mod(k, 32) == 0 .and. k < 280) then
        r = chords(min(8, k / 32))
        p = merge(0.75, 1.0, k > 150 .and. k < 200)
        call pad(real(r, r4), 0.19 * p, 8.5); call pad(r + 7.0_r4, 0.13 * p, 8.5)
        if (k < 150 .or. k > 200) call pad(r + 16.0_r4 - merge(1, 0, mod(r, 12) == 9 .or. mod(r, 12) == 4), 0.09, 8.5)
        call note(warm, r + 0.0_r4, 0.24, 1.2, 4.5, 3.0, 0.0, 0.5, 9.0)
      end if
      if (a > 11 .and. a < 38 .and. mod(k, 2) == 0) then   ! falling arpeggio as the submarine sinks
        r = chords(min(8, k / 32))
        call note(bell, r + 24.0_r4 + falling(mod(k / 2, 4)), 0.12, 0.003, 0.03, 1.6, 0.7 * sn(k * 0.11), 1.0, 9.0)
      end if
      if (mod(k, 24) == 8 .and. a > 13 .and. a < 48) call ping()
      if (k == 158 .or. k == 176) call song(45.0_r4, 0.34)
      if (k == 166) call song(52.0_r4, 0.26)
      if (k == 186) then                       ! something looks back
        call note(sine, 28.0, 0.5, 0.03, 1.0, 3.5, 0.0, 1.0, 9.0); call note(reed, 40.0, 0.34, 0.03, 1.0, 3.5, 0.0, 0.3, 2.0)
        call note(saw, 46.0, 0.12, 0.6, 1.0, 2.5, 0.4, 0.2, 9.0)
        call note(hiss, 60.0, 0.22, 1.2, 0.2, 2.5, 0.0, 0.08, 9.0)
      end if
      if (a > 50 .and. a < 72) then            ! arrival
        r = chords(min(8, k / 32))
        if (mod(k, 8) == 0) call note(warm, r + 0.0_r4, 0.36, 0.005, 0.1, 1.2, 0.0, 0.7, 9.0)
        call note(warm, r + 24.0_r4 + arp(mod(k, 8)) + merge(1, 0, (r == 41 .or. r == 36 .or. r == 43) .and. arp(mod(k, 8)) == 15), &
          0.13, 0.004, 0.05, 0.8, 0.8 * sn(k * 0.09), 0.9, 0.8)
        if (mod(k, 16) == 0) call note(reed, r + 31.0_r4, 0.13, 0.3, 1.6, 1.4, 0.2, 0.35, 9.0)
      end if
      if (k == 288) then
        call pad(45.0, 0.2, 9.0); call pad(52.0, 0.15, 9.0); call pad(61.0, 0.12, 9.0)
        call note(warm, 45.0, 0.22, 0.8, 5.0, 4.0, 0.0, 0.5, 9.0)
      end if
    end select
  end subroutine
end module
