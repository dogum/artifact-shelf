! The compiler quietly expects a few library routines to exist. On a bare machine they don't, so here they
! are. The first three are machine code stored in Fortran arrays that carry the names the compiler looks for.
module libc
  use iso_c_binding, only: i4 => c_int32_t, c_char, c_loc
  implicit none
  integer(i4), bind(C, name='memcpy') :: copy_code(9) = [ &      ! rep movsd, then the odd bytes
    int(z'7C8B5756'), int(z'748B0C24'), int(z'4C8B1024'), int(z'F8891424'), int(z'E9C1CA89'), &
    int(z'89A5F302'), int(z'03E183D1'), int(z'5E5FA4F3'), int(z'909090C3')]
  integer(i4), bind(C, name='memmove') :: move_code(9) = [ &     ! same, but safe when the two areas overlap
    int(z'7C8B5756'), int(z'748B0C24'), int(z'4C8B1024'), int(z'F8891424'), int(z'0976F739'), &
    int(z'FF0F7C8D'), int(z'FF0E748D'), int(z'FCA4F3FD'), int(z'90C35E5F')]
  integer(i4), bind(C, name='memset') :: fill_code(10) = [ &     ! rep stosd, then the odd bytes
    int(z'247C8B57'), int(z'44B60F08'), int(z'C0690C24'), int(z'01010101'), int(z'10244C8B'), &
    int(z'E9C1CA89'), int(z'89ABF302'), int(z'03E183D1'), int(z'8B5FAAF3'), int(z'C3042444')]
  integer(i4), target, save :: scratch(16384)  ! short-lived memory for joining strings, reused in a loop
  integer(i4), save :: scratch_at = 1
contains
  function malloc(n) bind(C, name='malloc') result(address)
    integer(i4), value :: n
    integer(i4) :: address, words
    words = (n + 15) / 16 * 4
    if (scratch_at + words > size(scratch)) scratch_at = 1
    address = transfer(c_loc(scratch(scratch_at)), address); scratch_at = scratch_at + words
  end function
  subroutine free(address) bind(C, name='free')
    integer(i4), value :: address
  end subroutine
  subroutine join(n, both, n1, a, n2, b) bind(C, name='_gfortran_concat_string')
    integer(i4), value :: n, n1, n2
    character(kind=c_char), intent(out) :: both(n)
    character(kind=c_char), intent(in) :: a(n1), b(n2)
    integer :: i
    do i = 1, n1
      both(i) = a(i)
    end do
    do i = 1, n2
      both(n1 + i) = b(i)
    end do
  end subroutine
end module
