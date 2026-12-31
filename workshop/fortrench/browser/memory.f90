! FORTRENCH - short-lived memory for joining strings and passing slices of arrays, reused in a loop.
module memory
  use iso_c_binding, only: i4 => c_int32_t, c_int64_t, c_loc, c_ptr
  implicit none
  integer(i4), target, save :: scratch(262144)
  integer(i4), save :: scratch_at = 1
contains
  type(c_ptr) function malloc(n) bind(C, name='malloc')
    integer(c_int64_t), value :: n
    integer(i4) :: words
    words = int(n + 15, i4) / 16 * 4
    if (scratch_at + words > size(scratch)) scratch_at = 1
    malloc = c_loc(scratch(scratch_at)); scratch_at = scratch_at + words
  end function
  subroutine free(address) bind(C, name='free')
    type(c_ptr), value :: address
  end subroutine
end module
