! BARD - a small GPT that writes like Shakespeare, one letter at a time, on a bare machine.
! "Speak" uses a network trained beforehand by train.f90. "Learn" starts a newborn network from random
! numbers and trains it here, while you watch, on part of Romeo and Juliet.
module bard
  use gpt
  use art, only: w, h, water, lamp, pour, shade, frame, line, glow, pen, small, mono, title, digits, chance, sn, light
  use ocean, only: specks
  use brain
  use sound, only: play, bard_tune, sea, effect
  use machine, only: touching, tapped, touch_x, touch_y, pressed, seconds, slice, r8
  implicit none
  type(net), parameter :: big = net(96, 96, 3, 6), tiny_ = net(32, 32, 1, 4)
  integer, parameter :: brain_size = (2 * vocab + 96) * 96 + 3 * 12 * 96 * 96
  integer, parameter :: tiny_size = (2 * vocab + 32) * 32 + 12 * 32 * 32
  integer, parameter :: wide = 41, tall = 17
  real(r4), save :: p(brain_size), odds(vocab)
  real(r4), save :: ck(96, 96, 3, 2), cv(96, 96, 3, 2)      ! two memories, so one is always ready to take over
  integer :: here(2), front = 1
  ! the page of text
  integer, save :: page(wide, tall), age(wide, tall), cx = 1, cy = 1, count_ = 0
  integer, save :: spot_x(200), spot_y(200)
  integer :: last = 0, queue(24), queued = 0, breaks = 0
  real(r4) :: heat = 0.7, pause = 0
  logical :: learning = .false.
  ! the newborn network
  real(r4), save :: tp(tiny_size), tg(tiny_size), m1(tiny_size), m2(tiny_size)
  integer, save :: story(text_size)
  integer :: steps = 0, born = 77, seen = 0, part = 0
  real(r4), save :: loss = 4.16, curve(0:287) = 0
  integer :: curve_n = 0
  character(38), save :: tries(6) = ' '
  integer, save :: tries_at(6) = 0
  integer :: tries_n = 0
  real(r4) :: took = 0, since = 0
contains
  subroutine bard_start()                      ! unpack the 8-bit weights
    integer :: i, k, b
    do i = 0, brain_size - 1
      b = ibits(packed(i / 4 + 1), 8 * mod(i, 4), 8)
      if (b > 127) b = b - 256
      p(i + 1) = b * as_real(scales(i / block_size + 1))
    end do
    do i = 0, text_size - 1
      k = ibits(text_words(i / 4 + 1), 8 * mod(i, 4), 8)
      story(i + 1) = code_of(k)
    end do
  end subroutine
  pure integer function code_of(c)             ! from ASCII to the network's own alphabet
    integer, intent(in) :: c
    integer :: i
    code_of = 0
    do i = 1, len(letters)
      if (iachar(letters(i:i)) == c) code_of = i
    end do
  end function
  subroutine bard_open()
    call play(bard_tune); sea = 0.12
    learning = .false.; call prompt('ROMEO:')
  end subroutine
  subroutine prompt(who)
    character(*), intent(in) :: who
    integer :: i
    page = 0; age = 999; cx = 1; cy = 1; here = 0; front = 1; count_ = 0; last = 0; breaks = 0
    queued = len(who) + 1; pause = 0
    do i = 1, len(who)
      queue(i) = code_of(iachar(who(i:i)))
    end do
    queue(queued) = 0
  end subroutine

  ! ---------- speaking ----------
  subroutine speak()                           ! think of one more letter
    integer :: c, k, back_
    if (here(front) >= big%t) then             ! this memory is full: switch to the other, which knows the last half
      front = 3 - front; here(3 - front) = 0
    end if
    here(front) = here(front) + 1
    back_ = 3 - front
    if (here(front) > big%t / 2) then          ! the second memory listens in
      here(back_) = here(back_) + 1
      call think(big, brain_size, p, last, here(back_), ck(1, 1, 1, back_), cv(1, 1, 1, back_), odds)
    end if
    call think(big, brain_size, p, last, here(front), ck(1, 1, 1, front), cv(1, 1, 1, front), odds)
    if (queued > 0) then                       ! still reading the prompt
      c = queue(1); queued = queued - 1
      do k = 1, queued
        queue(k) = queue(k + 1)
      end do
    else
      c = pick(odds, heat, chance())
      if (last == 0 .and. breaks >= 2 .and. c == 0) c = pick(odds, heat, chance())
    end if
    breaks = merge(breaks + 1, 0, c == 0)
    k = mod(count_, 200) + 1; count_ = count_ + 1
    spot_x(k) = cx; spot_y(k) = cy
    call write_(c); last = c
  end subroutine
  subroutine write_(c)                         ! put a letter on the page, scrolling when it's full
    integer, intent(in) :: c
    integer :: i, k, from
    if (c == 0) then
      cx = 1; cy = cy + 1
    else
      if (cx > wide) then                      ! wrap the whole word, not half of it
        from = wide + 1
        do i = wide, wide - 12, -1
          if (page(i, cy) == 1) exit
          from = i
        end do
        if (from <= wide - 12) from = wide + 1
        cx = 3; cy = cy + 1; call scroll()
        do i = from, wide
          if (c == 1) exit
          page(cx, cy) = page(i, cy - 1); age(cx, cy) = age(i, cy - 1); page(i, cy - 1) = 0; cx = cx + 1
        end do
        do k = 1, 200
          if (spot_y(k) == cy - 1 .and. spot_x(k) >= from) then
            spot_x(k) = spot_x(k) - from + 3; spot_y(k) = cy
          end if
        end do
        k = mod(count_ - 1, 200) + 1; spot_x(k) = cx; spot_y(k) = cy
        if (c == 1) return
      end if
      page(cx, cy) = c; age(cx, cy) = 0; cx = cx + 1
    end if
    call scroll()
  end subroutine
  subroutine scroll()
    integer :: i, j
    if (cy <= tall) return
    do j = 1, tall - 1
      do i = 1, wide
        page(i, j) = page(i, j + 1); age(i, j) = age(i, j + 1)
      end do
    end do
    page(:, tall) = 0; cy = tall; spot_y = spot_y - 1
  end subroutine

  ! ---------- learning ----------
  subroutine be_born()
    born = ior(int(chance() * 1e8), 1); call start(tiny_, tiny_size, tp, born)
    tg = 0; m1 = 0; m2 = 0; steps = 0; seen = 0; part = 0; loss = 4.16; curve_n = 0; tries_n = 0; took = 0; since = 99
  end subroutine
  subroutine study(until)                      ! read passages and adjust, until time is up
    real(r8), intent(in) :: until
    integer :: k, at
    real(r4) :: l, rate
    do
      at = 1 + int(chance() * (text_size - tiny_%t - 1))
      call learn(tiny_, tiny_size, tp, tg, story(at), story(at + 1), l)
      loss = loss + 0.012 * (l - loss); seen = seen + tiny_%t; part = part + 1
      if (seconds() > until .and. part < 4) exit
      if (part < 4) cycle                      ! four passages make one step
      part = 0; steps = steps + 1; tg = tg * 0.25
      rate = 0.009 * min(1.0, steps / 30.0) / (1 + steps / 2500.0)
      call adam(tiny_size, tp, tg, m1, m2, rate, steps)
      if (mod(steps, 8) == 0) then
        if (curve_n == 288) then               ! squash the graph to make room
          do k = 0, 143
            curve(k) = (curve(2 * k) + curve(2 * k + 1)) / 2
          end do
          curve_n = 144
        end if
        if (mod(steps, 8 * squeeze()) == 0) then
          curve(curve_n) = loss; curve_n = curve_n + 1
        end if
      end if
      if (seconds() > until) exit
    end do
  end subroutine
  integer function squeeze()
    squeeze = 1
    do while (steps / (8 * squeeze) >= 288)
      squeeze = squeeze * 2
    end do
  end function
  subroutine attempt()                         ! what can it write now?
    real(r4) :: tk(32, 32, 1), tv(32, 32, 1), y(vocab)
    integer :: i, c, n
    c = 0; n = tries_n + 1
    if (n > 6) then
      do n = 1, 5
        do i = 1, 38
          tries(n)(i:i) = tries(n + 1)(i:i)
        end do
        tries_at(n) = tries_at(n + 1)
      end do
      n = 6
    end if
    tries_n = n; tries_at(n) = steps
    do i = 1, 38
      tries(n)(i:i) = ' '
    end do
    do i = 1, 32
      call think(tiny_, tiny_size, tp, c, i, tk, tv, y)
      c = pick(y, 0.7, chance())
      tries(n)(i:i) = merge(' ', letters(max(1, c):max(1, c)), c == 0)
    end do
  end subroutine

  ! ---------- the screen ----------
  subroutine bard_frame(t, dt)
    real(r4), intent(in) :: t, dt
    integer :: i, j, k, c, s, order(5), b
    real(r4) :: f, q, best, total, x, y
    logical :: down
    if (tapped) then
      if (touch_y > 438) then
        b = min(3, touch_x / 80); call effect(3)
        if (b < 3) then
          learning = .false.
          select case (b)
          case (0); call prompt('ROMEO:')
          case (1); call prompt('JULIET:')
          case (2); call prompt('KING RICHARD III:')
          end select
        else
          if (.not. learning .or. steps > 0) call be_born()
          learning = .true.
        end if
      end if
    end if
    if (touching .and. .not. learning .and. touch_y > 392 .and. touch_y < 434) &
      heat = 0.2 + 1.2 * max(0.0, min(1.0, (touch_x - 78) / 192.0))
    call water(t * 0.5, 0.80, 0.5, 0.2)
    call lamp(160.0, 40.0, 260.0, 52.0, 30.0, 8.0); call lamp(160.0, 470.0, 240.0, 34.0, 18.0, 4.0)
    if (.not. learning) then
      do i = 1, 24                             ! thoughts flicker behind the page
        f = abs(p(mod(i * 977 + count_ * 31, brain_size) + 1)) * 6
        call lamp(12.0 + 13 * i, 96 + 22 * sn(i * 0.23 + t * 0.03), 26.0, 60 * f, 34 * f, 12 * f)
      end do
    end if
    call pour()
    call specks(t, 0.0, t * 0.01, 70.0)
    call pen(255, 238, 214); call title('BARD', w / 2, 2, 245, 1)

    if (learning) then
      call study(seconds() + slice); took = took + dt; since = since + dt
      if (since > 3.2 .or. steps < 3 .and. tries_n == 0) then
        call attempt(); since = 0
      end if
      call class_room(t)
    else
      ! ----- what it thinks comes next
      pause = pause - dt
      if (pause <= 0) then
        call speak(); pause = 0
        if (last == 0) pause = 0.10
      end if
      call pen(255, 190, 110); call small('What it expects next', 14, 46, 210, 0)
      total = 0; best = maxval(odds)
      do i = 1, vocab
        total = total + expo((odds(i) - best) / heat)
      end do
      order = 0
      do k = 1, 5
        best = -1e9
        do i = 1, vocab
          if (any(order(1:k-1) == i)) cycle
          if (odds(i) > best) then
            best = odds(i); order(k) = i
          end if
        end do
        q = expo((odds(order(k)) - maxval(odds)) / heat) / total
        j = 64 + (k - 1) * 13; c = order(k) - 1
        call pen(255, 235, 205)
        if (c == 0) then
          call small('new line', 14, j - 1, 225, 0)
        else if (c == 1) then
          call small('space', 14, j - 1, 225, 0)
        else
          call mono(letters(c:c), 40, j, 255)
        end if
        call pen(330, 200, 90)
        do i = 0, 5
          call line(64.0, j + 3.0 + i, 65 + 200 * q, j + 3.0 + i, 90.0, 235.0)
        end do
        call pen(255, 215, 160); i = int(q * 100 + 0.5); call small(digits(i, merge(1, merge(2, 3, i < 100), i < 10)) // '%', 306, j - 1, 215, 2)
      end do
      ! ----- the page: letters light up as the network looks back at them
      do j = 1, tall
        do i = 1, wide
          c = page(i, j)
          if (c <= 1) cycle
          age(i, j) = min(999, age(i, j) + 1)
          if (age(i, j) < 24) then
            call pen(420, 300, 170); s = 255
          else
            call pen(255, 226, 186); s = 178
          end if
          call mono(letters(c:c), 16 + (i - 1) * 7, 142 + (j - 1) * 14, s)
        end do
      end do
      call pen(430, 250, 90)
      do k = 1, here(front)
        f = gaze(k)
        if (f < 0.04) cycle
        i = count_ - here(front) + k - 1
        if (i < 1) cycle
        i = mod(i - 1, 200) + 1
        if (spot_y(i) < 1) cycle
        call glow(16 + (spot_x(i) - 1) * 7 + 3.5, 142 + (spot_y(i) - 1) * 14 + 6.0, 9.0, 330 * f)
      end do
      call pen(500, 380, 220); call glow(16 + (cx - 1) * 7 + 3.0, 142 + (cy - 1) * 14 + 6.0, 11.0, 200.0)
      ! ----- how daring it is
      call pen(255, 190, 110); call small('Calm', 60, 404, 220, 2); call small('Wild', 284, 404, 220, 0)
      x = 78 + 192 * (heat - 0.2) / 1.2
      call line(78.0, 411.0, 270.0, 411.0, 130.0, 130.0); call line(78.0, 412.0, 270.0, 412.0, 130.0, 130.0)
      call pen(430, 270, 110); call glow(x, 411.5, 13.0, 255.0)
    end if
    do i = 0, 3                                ! buttons
      down = merge(learning, .not. learning .and. .false., i == 3)
      call shade(8 + i * 77, 440, 73, 30, 130)
      call pen(255, 200, 120); call frame(8 + i * 77, 440, 73, 30, merge(255.0, 130.0, down))
      call pen(255, 235, 205)
      select case (i)
      case (0); call small('Romeo', 44, 448, 250, 1)
      case (1); call small('Juliet', 121, 448, 250, 1)
      case (2); call small('Richard', 198, 448, 250, 1)
      case (3); call small('Learn', 275, 448, 250, 1)
      end select
    end do
  end subroutine
  subroutine class_room(t)
    real(r4), intent(in) :: t
    integer :: i, n
    real(r4) :: x0, y0, x1, y1
    call pen(255, 226, 186)
    call small('A newborn network is reading Romeo and Juliet', w / 2, 46, 235, 1)
    call pen(255, 190, 110)
    call small('Steps', 16, 70, 200, 0); call small('Letters read', 96, 70, 200, 0); call small('Seconds', 196, 70, 200, 0)
    call small('Surprise', 304, 70, 200, 2)
    call pen(255, 238, 214)
    call small(digits(steps, 5), 16, 86, 255, 0); call small(digits(seen, 7), 96, 86, 255, 0)
    call small(digits(int(took), 3), 196, 86, 255, 0)
    call small(digits(int(loss), 1) // '.' // digits(int((loss - int(loss)) * 100), 2), 304, 86, 255, 2)
    call shade(14, 108, 292, 118, 120); call pen(255, 200, 120); call frame(14, 108, 292, 118, 110.0)
    call small('guessing at random', 298, 112, 130, 2)
    call pen(255, 200, 120); call line(16.0, 127.0, 304.0, 127.0, 60.0, 60.0)
    call pen(420, 260, 100); n = curve_n
    do i = 1, n - 1
      x0 = 16 + 287.0 * (i - 1) / max(1, n - 1); x1 = 16 + 287.0 * i / max(1, n - 1)
      y0 = 127 + (4.16 - curve(i - 1)) * 36; y1 = 127 + (4.16 - curve(i)) * 36
      call line(x0, min(224.0, y0), x1, min(224.0, y1), 255.0, 255.0)
      call line(x0, min(224.0, y0 + 1), x1, min(224.0, y1 + 1), 160.0, 160.0)
    end do
    if (n > 1) call glow(303.0, min(222.0, 127 + (4.16 - curve(n - 1)) * 36), 9.0, 200 + 55 * sn(t))
    call pen(255, 190, 110); call small('What it writes, by step', 16, 238, 210, 0)
    do i = 1, tries_n
      call pen(255, 190, 110); call mono(digits(tries_at(i), 5), 16, 260 + (i - 1) * 24, 190)
      call pen(255, 232, 200)
      if (i == tries_n) call pen(420, 300, 170)
      call mono(tries(i)(1:34), 64, 260 + (i - 1) * 24, 235)
    end do
    call pen(255, 200, 150)
    call small('Tap Learn again to start over', w / 2, 412, 170, 1)
  end subroutine
end module
