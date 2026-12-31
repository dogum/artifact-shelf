! FORTRENCH - where the processor arrives, straight from the boot loader.
subroutine kmain(info) bind(C, name='kmain')
  use station
  implicit none
  integer(i4), value :: info
  real(r8) :: next
  call start_up(info)
  call warm_up(begin_at)
  before = seconds(); mark = before; next = before
  do
    call one_frame()
    next = max(next + merge(1 / 60.0_r8, 1 / 30.0_r8, fast), seconds() - 0.001_r8)
    call wait_until(next)
  end do
end subroutine
