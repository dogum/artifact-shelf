! A GPT, from scratch: attention, backpropagation and the Adam optimiser.
! The same file is compiled twice: into the trainer that runs on Linux, and into the operating system.
! It uses no library at all, not even exp() or log().
module gpt
  implicit none
  integer, parameter :: r4 = 4, vocab = 64
  ! character set: 0 is newline, then the 63 characters the text is reduced to
  character(63), parameter :: letters = &
    " !',-.:;?ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz&3"
  type net                                    ! the shape of a network
    integer :: d, t, l, h                     ! width, context length, layers, attention heads
  end type
  real(r4), save :: gaze(512) = 0              ! how much the last layer looked back at each earlier character
contains
  pure integer function weights(n)            ! how many numbers the network holds
    type(net), intent(in) :: n
    weights = (2 * vocab + n%t) * n%d + n%l * 12 * n%d * n%d
  end function

  ! ---------- the maths library a bare machine doesn't have ----------
  elemental real(r4) function expo(x)
    real(r4), intent(in) :: x
    real(r4) :: f, y, power
    integer :: k, bits
    equivalence (power, bits)                 ! two names for the same memory
    y = max(min(x, 80.0_r4), -80.0_r4) * 1.44269504_r4
    k = int(y + 128.5_r4) - 128
    f = (y - real(k, r4)) * 0.693147181_r4
    f = 1 + f * (1 + f * (0.5_r4 + f * (0.166666667_r4 + f * (0.0416666667_r4 + f * 0.00833333333_r4))))
    bits = ishft(k + 127, 23); expo = f * power   ! a power of two, written directly into the number's bits
  end function
  elemental real(r4) function logn(x)
    real(r4), intent(in) :: x
    integer :: i, k
    real(r4) :: m, s, t
    equivalence (m, i)
    m = max(x, 1e-30_r4); k = ishft(i, -23) - 127
    i = ior(iand(i, 8388607), 1065353216)
    if (m > 1.41421356_r4) then
      m = m * 0.5_r4; k = k + 1
    end if
    t = (m - 1) / (m + 1); s = t * t
    logn = real(k, r4) * 0.693147181_r4 + 2 * t * (1 + s * (0.333333333_r4 + s * (0.2_r4 + s * 0.142857143_r4)))
  end function

  elemental real(r4) function as_real(b)      ! read a whole number's bits as a decimal number
    integer, intent(in) :: b
    integer :: i
    real(r4) :: f
    equivalence (i, f)
    i = b; as_real = f
  end function

  ! ---------- building blocks ----------
  subroutine mul(w, x, y, no, ni, t)          ! y = w x, for t columns
    integer, intent(in) :: no, ni, t
    real(r4), intent(in) :: w(no, ni), x(ni, t)
    real(r4), intent(out) :: y(no, t)
    integer :: i, j
    do i = 1, t
      y(:, i) = 0
      do j = 1, ni - 3, 4
        y(:, i) = y(:, i) + x(j, i) * w(:, j) + x(j+1, i) * w(:, j+1) + x(j+2, i) * w(:, j+2) + x(j+3, i) * w(:, j+3)
      end do
    end do
  end subroutine
  subroutine back(w, gw, x, gx, gy, no, ni, t)   ! gradients of mul
    integer, intent(in) :: no, ni, t
    real(r4), intent(in) :: w(no, ni), x(ni, t), gy(no, t)
    real(r4), intent(inout) :: gw(no, ni), gx(ni, t)
    integer :: i, j, k
    real(r4) :: s
    do j = 1, ni
      do i = 1, t
        if (x(j, i) /= 0) gw(:, j) = gw(:, j) + x(j, i) * gy(:, i)
      end do
    end do
    do i = 1, t
      do j = 1, ni
        s = 0
        do k = 1, no
          s = s + w(k, j) * gy(k, i)
        end do
        gx(j, i) = gx(j, i) + s
      end do
    end do
  end subroutine
  subroutine norm(x, y, s, d, t)              ! scale each column to unit size
    integer, intent(in) :: d, t
    real(r4), intent(in) :: x(d, t)
    real(r4), intent(out) :: y(d, t), s(t)
    integer :: i, k
    real(r4) :: q
    do i = 1, t
      q = 0
      do k = 1, d
        q = q + x(k, i) * x(k, i)
      end do
      s(i) = 1 / sqrt(q / d + 1e-5_r4)
      y(:, i) = x(:, i) * s(i)
    end do
  end subroutine
  subroutine back_norm(y, s, gx, gy, d, t)
    integer, intent(in) :: d, t
    real(r4), intent(in) :: y(d, t), s(t), gy(d, t)
    real(r4), intent(inout) :: gx(d, t)
    integer :: i, k
    real(r4) :: q
    do i = 1, t
      q = 0
      do k = 1, d
        q = q + y(k, i) * gy(k, i)
      end do
      gx(:, i) = gx(:, i) + s(i) * (gy(:, i) - y(:, i) * (q / d))
    end do
  end subroutine

  ! ---------- one training example: forward, loss, backward ----------
  ! layout of p: token table, position table, output table, then per layer q k v o (d*d each), up (4d*d), down (d*4d)
  subroutine learn(n, np, p, g, tok, tgt, loss)
    type(net), intent(in) :: n
    integer, intent(in) :: np, tok(n%t), tgt(n%t)
    real(r4), intent(in) :: p(np)
    real(r4), intent(inout) :: g(np)          ! gradients are added here
    real(r4), intent(out) :: loss
    real(r4), dimension(n%d, n%t, n%l) :: a, q, k, v, z, b
    real(r4), dimension(n%d, n%t) :: x, e, o, gx, gq, gk, gv, gz, ga
    real(r4) :: m(4 * n%d, n%t, n%l), gm(4 * n%d, n%t), att(n%t, n%t, n%h, n%l), c(n%t)
    real(r4) :: sa(n%t, n%l), sb(n%t, n%l), sf(n%t), se(n%t), y(vocab, n%t), s, sc
    integer :: d, t, i, j, l, h, dh, w, u, r
    d = n%d; t = n%t; dh = d / n%h; sc = 1 / sqrt(real(dh, r4))
    do i = 1, t
      x(:, i) = p(tok(i) * d + 1:tok(i) * d + d) + p((vocab + i - 1) * d + 1:(vocab + i) * d)
    end do
    e = x
    call norm(e, x, se, d, t)
    do l = 1, n%l
      w = (2 * vocab + t) * d + (l - 1) * 12 * d * d; u = d * d
      call norm(x, a(1, 1, l), sa(1, l), d, t)
      call mul(p(w + 1), a(1, 1, l), q(1, 1, l), d, d, t)
      call mul(p(w + u + 1), a(1, 1, l), k(1, 1, l), d, d, t)
      call mul(p(w + 2 * u + 1), a(1, 1, l), v(1, 1, l), d, d, t)
      do i = 1, t
        z(:, i, l) = 0
        do h = 1, n%h
          r = (h - 1) * dh
          do j = 1, i
            s = 0
            do w = r + 1, r + dh
              s = s + q(w, i, l) * k(w, j, l)
            end do
            c(j) = s * sc
          end do
          s = maxval(c(1:i)); c(1:i) = expo(c(1:i) - s); c(1:i) = c(1:i) / sum(c(1:i))
          att(1:i, i, h, l) = c(1:i)
          do j = 1, i
            z(r+1:r+dh, i, l) = z(r+1:r+dh, i, l) + c(j) * v(r+1:r+dh, j, l)
          end do
        end do
      end do
      w = (2 * vocab + t) * d + (l - 1) * 12 * d * d
      call mul(p(w + 3 * u + 1), z(1, 1, l), o, d, d, t)
      x = x + o
      call norm(x, b(1, 1, l), sb(1, l), d, t)
      call mul(p(w + 4 * u + 1), b(1, 1, l), m(1, 1, l), 4 * d, d, t)
      m(:, :, l) = max(m(:, :, l), 0.0_r4)
      call mul(p(w + 8 * u + 1), m(1, 1, l), o, d, 4 * d, t)
      x = x + o
    end do
    call norm(x, o, sf, d, t)
    call mul_head(p((vocab + t) * d + 1), o, y, d, t)
    loss = 0
    do i = 1, t
      s = maxval(y(:, i)); y(:, i) = expo(y(:, i) - s); y(:, i) = y(:, i) / sum(y(:, i))
      loss = loss - logn(y(tgt(i) + 1, i)) / t
      y(tgt(i) + 1, i) = y(tgt(i) + 1, i) - 1
      y(:, i) = y(:, i) / t
    end do

    gz = 0; gx = 0
    call back_head(p((vocab + t) * d + 1), g((vocab + t) * d + 1), o, gz, y, d, t)
    call back_norm(o, sf, gx, gz, d, t)
    do l = n%l, 1, -1
      w = (2 * vocab + t) * d + (l - 1) * 12 * d * d; u = d * d
      gm = 0; gz = 0
      call back(p(w + 8 * u + 1), g(w + 8 * u + 1), m(1, 1, l), gm, gx, d, 4 * d, t)
      where (m(:, :, l) <= 0) gm = 0
      call back(p(w + 4 * u + 1), g(w + 4 * u + 1), b(1, 1, l), gz, gm, 4 * d, d, t)
      call back_norm(b(1, 1, l), sb(1, l), gx, gz, d, t)
      gz = 0; gq = 0; gk = 0; gv = 0; ga = 0
      call back(p(w + 3 * u + 1), g(w + 3 * u + 1), z(1, 1, l), gz, gx, d, d, t)
      do i = 1, t
        do h = 1, n%h
          r = (h - 1) * dh
          do j = 1, i
            s = 0
            do w = r + 1, r + dh
              s = s + gz(w, i) * v(w, j, l)
            end do
            c(j) = s
            gv(r+1:r+dh, j) = gv(r+1:r+dh, j) + att(j, i, h, l) * gz(r+1:r+dh, i)
          end do
          s = 0
          do j = 1, i
            s = s + c(j) * att(j, i, h, l)
          end do
          do j = 1, i
            c(j) = att(j, i, h, l) * (c(j) - s) * sc
            gq(r+1:r+dh, i) = gq(r+1:r+dh, i) + c(j) * k(r+1:r+dh, j, l)
            gk(r+1:r+dh, j) = gk(r+1:r+dh, j) + c(j) * q(r+1:r+dh, i, l)
          end do
        end do
      end do
      w = (2 * vocab + t) * d + (l - 1) * 12 * d * d
      call back(p(w + 1), g(w + 1), a(1, 1, l), ga, gq, d, d, t)
      call back(p(w + u + 1), g(w + u + 1), a(1, 1, l), ga, gk, d, d, t)
      call back(p(w + 2 * u + 1), g(w + 2 * u + 1), a(1, 1, l), ga, gv, d, d, t)
      call back_norm(a(1, 1, l), sa(1, l), gx, ga, d, t)
    end do
    call norm(e, x, se, d, t); gz = 0
    call back_norm(x, se, gz, gx, d, t)
    do i = 1, t
      g(tok(i) * d + 1:tok(i) * d + d) = g(tok(i) * d + 1:tok(i) * d + d) + gz(:, i)
      g((vocab + i - 1) * d + 1:(vocab + i) * d) = g((vocab + i - 1) * d + 1:(vocab + i) * d) + gz(:, i)
    end do
  end subroutine
  subroutine mul_head(w, x, y, d, t)
    integer, intent(in) :: d, t
    real(r4), intent(in) :: w(vocab, d), x(d, t)
    real(r4), intent(out) :: y(vocab, t)
    call mul(w, x, y, vocab, d, t)
  end subroutine
  subroutine back_head(w, gw, x, gx, gy, d, t)
    integer, intent(in) :: d, t
    real(r4), intent(in) :: w(vocab, d), x(d, t), gy(vocab, t)
    real(r4), intent(inout) :: gw(vocab, d), gx(d, t)
    call back(w, gw, x, gx, gy, vocab, d, t)
  end subroutine

  ! ---------- Adam: nudge every weight against its gradient ----------
  subroutine adam(np, p, g, m1, m2, rate, step)
    integer, intent(in) :: np, step
    real(r4), intent(in) :: rate
    real(r4), intent(inout) :: p(np), g(np), m1(np), m2(np)
    real(r4) :: c1, c2
    integer :: i
    c1 = 1 / (1 - expo(step * logn(0.9_r4))); c2 = 1 / (1 - expo(step * logn(0.99_r4)))
    do i = 1, np
      m1(i) = 0.9_r4 * m1(i) + 0.1_r4 * g(i)
      m2(i) = 0.99_r4 * m2(i) + 0.01_r4 * g(i) * g(i)
      p(i) = p(i) - rate * (m1(i) * c1 / (sqrt(m2(i) * c2) + 1e-8_r4))
      g(i) = 0
    end do
  end subroutine

  ! ---------- writing: feed one character, get odds for the next ----------
  subroutine think(n, np, p, tok, pos, ck, cv, y)
    type(net), intent(in) :: n
    integer, intent(in) :: np, tok, pos       ! pos counts from 1 to n%t
    real(r4), intent(in) :: p(np)
    real(r4), intent(inout) :: ck(n%d, n%t, n%l), cv(n%d, n%t, n%l)   ! what it remembers of the text so far
    real(r4), intent(out) :: y(vocab)
    real(r4) :: x(n%d), a(n%d), q(n%d), z(n%d), m(4 * n%d), c(n%t), s, u1(1)
    integer :: d, l, h, j, w, u, r, dh, i
    d = n%d; dh = d / n%h; u = d * d
    a = p(tok * d + 1:tok * d + d) + p((vocab + pos - 1) * d + 1:(vocab + pos) * d)
    call norm(a, x, u1, d, 1)
    do l = 1, n%l
      w = (2 * vocab + n%t) * d + (l - 1) * 12 * d * d
      call norm(x, a, u1, d, 1)
      call mul(p(w + 1), a, q, d, d, 1)
      call mul(p(w + u + 1), a, ck(1, pos, l), d, d, 1)
      call mul(p(w + 2 * u + 1), a, cv(1, pos, l), d, d, 1)
      z = 0
      do h = 1, n%h
        r = (h - 1) * dh
        do j = 1, pos
          s = 0
          do i = r + 1, r + dh
            s = s + q(i) * ck(i, j, l)
          end do
          c(j) = s / sqrt(real(dh, r4))
        end do
        s = maxval(c(1:pos)); c(1:pos) = expo(c(1:pos) - s); c(1:pos) = c(1:pos) / sum(c(1:pos))
        if (h == 1) gaze(1:pos) = 0
        do j = 1, pos
          z(r+1:r+dh) = z(r+1:r+dh) + c(j) * cv(r+1:r+dh, j, l); gaze(j) = gaze(j) + c(j) / n%h
        end do
      end do
      call mul(p(w + 3 * u + 1), z, a, d, d, 1)
      x = x + a
      call norm(x, a, u1, d, 1)
      call mul(p(w + 4 * u + 1), a, m, 4 * d, d, 1)
      m = max(m, 0.0_r4)
      call mul(p(w + 8 * u + 1), m, a, d, 4 * d, 1)
      x = x + a
    end do
    call norm(x, a, u1, d, 1)
    call mul_head(p((vocab + n%t) * d + 1), a, y, d, 1)
  end subroutine
  integer function pick(y, heat, r)           ! choose a character from the odds; r is random in 0..1
    real(r4), intent(in) :: y(vocab), heat, r
    real(r4) :: c(vocab), s
    integer :: i
    s = maxval(y); c = expo((y - s) / heat); s = r * sum(c)
    pick = 0
    do i = 1, vocab
      s = s - c(i); pick = i - 1
      if (s <= 0) return
    end do
  end function

  subroutine start(n, np, p, seed)            ! random weights
    type(net), intent(in) :: n
    integer, intent(in) :: np
    integer, intent(inout) :: seed
    real(r4), intent(out) :: p(np)
    integer :: i, j, l, w
    real(r4) :: s
    do i = 1, np
      s = 0
      do j = 1, 6
        seed = ieor(seed, ishft(seed, 13)); seed = ieor(seed, ishft(seed, -17)); seed = ieor(seed, ishft(seed, 5))
        s = s + real(iand(seed, 65535), r4) / 65536 - 0.5_r4
      end do
      p(i) = s * 1.41421356_r4 / sqrt(real(n%d, r4))
    end do
    p((vocab + n%t) * n%d + 1:(2 * vocab + n%t) * n%d) = 0
    do l = 1, n%l                             ! layers begin by doing nothing
      w = (2 * vocab + n%t) * n%d + (l - 1) * 12 * n%d * n%d
      p(w + 3 * n%d**2 + 1:w + 4 * n%d**2) = 0; p(w + 8 * n%d**2 + 1:w + 12 * n%d**2) = 0
    end do
  end subroutine
end module
