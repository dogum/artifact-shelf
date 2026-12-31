! Trains the Shakespeare model on Linux with the same gpt.f90 that runs inside the operating system.
! Usage: train text.txt weights.bin minutes width context layers heads      (minutes = 0 runs the gradient check)
program train
  use gpt
  implicit none
  type(net) :: n
  integer :: np, i, b, step, seed, bytes, ts, unit, c, hold
  integer, parameter :: batch = 16
  integer, allocatable :: text(:), at(:)
  character(1), allocatable :: raw(:)
  character(200) :: arg(7)
  real(r4), allocatable :: p(:), g(:), gb(:, :), m1(:), m2(:), ema(:)
  real(r4) :: loss, l1, l2, avg, minutes, rate, frac, val
  integer(8) :: t0, t1, hz
  do i = 1, 7
    call get_command_argument(i, arg(i))
  end do
  read(arg(3), *) minutes; read(arg(4), *) n%d; read(arg(5), *) n%t; read(arg(6), *) n%l; read(arg(7), *) n%h
  inquire(file=trim(arg(1)), size=bytes)
  allocate(raw(bytes), text(bytes))
  open(newunit=unit, file=trim(arg(1)), access='stream', form='unformatted')
  read(unit) raw
  close(unit)
  ts = 0
  do i = 1, bytes
    c = index(letters, raw(i))
    if (raw(i) /= achar(10) .and. c == 0) cycle
    ts = ts + 1; text(ts) = c
  end do
  np = weights(n); hold = ts - ts / 20
  allocate(p(np), g(np), gb(np, batch), m1(np), m2(np), ema(np), at(batch))
  seed = 20261229; g = 0; m1 = 0; m2 = 0; gb = 0
  call start(n, np, p, seed)
  if (minutes == 0) then                      ! compare each gradient with a measured slope
    do i = 1, np
      if (p(i) == 0) p(i) = 0.05 * sin(real(i * 7))
    end do
    call learn(n, np, p, g, text(101), text(102), loss)
    do i = 1, 14
      c = 1 + (np - 1) / 13 * (i - 1)
      if (i == 1) c = text(101) * n%d + 3
      avg = p(c)
      p(c) = avg + 0.01; call learn(n, np, p, gb, text(101), text(102), l1)
      p(c) = avg - 0.01; call learn(n, np, p, gb, text(101), text(102), l2)
      p(c) = avg
      print '(i9, 2f12.6)', c, g(c), (l1 - l2) / 0.02
    end do
    stop
  end if
  print '(a,i0,a,i0,a)', 'weights ', np, ', characters ', ts, ''
  ema = p; avg = 4.2; step = 0
  call system_clock(t0, hz)
  do
    step = step + 1
    call system_clock(t1)
    frac = real(t1 - t0) / hz / 60 / minutes
    if (frac >= 1) exit
    rate = 0.004 * min(1.0, step / 200.0) * (1 - 0.95 * frac)
    do b = 1, batch
      at(b) = 1 + int(rnd() * (hold - n%t - 1))
    end do
    loss = 0
    !$omp parallel do private(l1) reduction(+:loss) schedule(static)
    do b = 1, batch
      call learn(n, np, p, gb(1, b), text(at(b)), text(at(b) + 1), l1)
      loss = loss + l1 / batch
    end do
    !$omp parallel do private(b)
    do i = 1, np
      g(i) = sum(gb(i, :)) / batch; gb(i, :) = 0
    end do
    call adam(np, p, g, m1, m2, rate, step)
    ema = ema + min(0.01, 1.0 / step) * (p - ema)
    avg = avg + 0.01 * (loss - avg)
    if (mod(step, 500) == 0) then
      print '(a,i7,a,f7.4,a,f6.1,a)', 'step ', step, '  loss ', avg, '  at ', frac * 100, '%'
      flush(6)
    end if
    if (mod(step, 2000) == 0) call save_model()
  end do
  val = 0
  do i = 1, 200                               ! score on text it never saw
    call learn(n, np, ema, g, text(hold + i * ((ts - hold) / 210)), text(hold + i * ((ts - hold) / 210) + 1), l1)
    val = val + l1 / 200
  end do
  print '(a,f7.4)', 'loss on unseen text ', val
  call save_model()
  call sample()
contains
  real(r4) function rnd()
    seed = ieor(seed, ishft(seed, 13)); seed = ieor(seed, ishft(seed, -17)); seed = ieor(seed, ishft(seed, 5))
    rnd = real(iand(ishft(seed, -7), 16777215)) / 16777216
  end function
  subroutine save_model()
    open(newunit=unit, file=trim(arg(2)), access='stream', form='unformatted', status='replace')
    write(unit) ema
    close(unit)
  end subroutine
  subroutine sample()
    real(r4) :: ck(n%d, n%t, n%l), cv(n%d, n%t, n%l), y(vocab)
    integer :: pos, j, k, past(700)
    past(1) = 0; pos = 0
    do j = 1, 699
      pos = pos + 1
      if (pos > n%t) then                     ! memory full: keep the newer half
        do k = 1, n%t / 2
          call think(n, np, ema, past(j - n%t / 2 + k - 1), k, ck, cv, y)
        end do
        pos = n%t / 2 + 1
      end if
      call think(n, np, ema, past(j), pos, ck, cv, y)
      past(j + 1) = pick(y, 0.7_r4, rnd())
    end do
    do j = 2, 700
      if (past(j) == 0) then
        write(*, '(a)')
      else
        write(*, '(a)', advance='no') letters(past(j):past(j))
      end if
    end do
    write(*, '(a)')
  end subroutine
end program
