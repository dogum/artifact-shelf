! FORTRENCH - the machine layer for a web browser. It offers the same services as the bare-PC version in
! os/machine.f90, so every other file is shared, word for word. The page supplies six small functions.
module machine
  use iso_c_binding, only: c_int32_t, c_float, c_double, c_loc, c_ptr
  implicit none
  integer, parameter :: i4 = c_int32_t, r4 = c_float, r8 = c_double
  interface
    real(c_double) function js_now() bind(C, name='js_now')              ! milliseconds
      import
    end function
    integer(c_int32_t) function js_clock(part) bind(C, name='js_clock')  ! hours, minutes or seconds, UTC
      import
      integer(c_int32_t), value :: part
    end function
    integer(c_int32_t) function js_card() bind(C, name='js_card')        ! frames of sound played so far
      import
    end function
    subroutine js_log(code) bind(C, name='js_log')                       ! one character of a message
      import
      integer(c_int32_t), value :: code
    end subroutine
  end interface
  integer, parameter :: ss = 2                 ! twice as sharp as the bare-PC version
  integer(i4), target, save :: screen_memory(320 * ss * 480 * ss) = 0
  integer(i4), pointer :: screen(:, :) => null()
  integer(2), target, save :: tape_memory(2, 8192) = 0
  real(r8) :: ticks_per_second = 0, boot_at = 0
  integer :: memory_mb = 32
  character(48) :: cpu_name = 'your browser, compiled'
  character(16), parameter :: card_name = 'Web Audio       '
  real(r8), parameter :: slice = 0.007_r8
  integer :: touch_x = 0, touch_y = 0, coming_x = 0, coming_y = 0
  logical :: touching = .false., tapped = .false., coming = .false., coming_tap = .false.
  logical :: key(0:127) = .false., pressed(0:127) = .false., coming_key(0:127) = .false.
contains
  subroutine machine_start(info)
    integer(i4), intent(in) :: info
    boot_at = js_now() + info
  end subroutine
  real(r8) function seconds()
    seconds = (js_now() - boot_at) / 1000
  end function
  subroutine clock(h, m, s)
    integer, intent(out) :: h, m, s
    h = js_clock(0); m = js_clock(1); s = js_clock(2)
  end subroutine
  subroutine read_input()                      ! take whatever arrived since the last frame
    integer :: i
    tapped = coming_tap; touching = coming .or. coming_tap; coming_tap = .false.
    touch_x = coming_x; touch_y = coming_y
    do i = 0, 127
      pressed(i) = coming_key(i); coming_key(i) = .false.
    end do
  end subroutine
  subroutine web_touch(state, x, y) bind(C, name='web_touch')   ! 0 up, 1 down, 2 moved
    integer(i4), value :: state, x, y
    coming_x = x; coming_y = y; coming = state /= 0
    if (state == 1) coming_tap = .true.
  end subroutine
  subroutine web_key(code, down) bind(C, name='web_key')
    integer(i4), value :: code, down
    if (down /= 0 .and. .not. key(iand(code, 127))) coming_key(iand(code, 127)) = .true.
    key(iand(code, 127)) = down /= 0
  end subroutine
  subroutine log(text)
    character(*), intent(in) :: text
    integer :: i
    do i = 1, len(text)
      call js_log(iachar(text(i:i)))
    end do
    call js_log(10)
  end subroutine
  subroutine open_screen(w, h)
    integer, intent(in) :: w, h
    screen(1:w, 1:h) => screen_memory
  end subroutine
  elemental integer function wire(c)           ! a web canvas wants blue first, and an opaque pixel
    integer, intent(in) :: c
    wire = ior(ior(ishft(iand(c, 255), 16), iand(c, int(z'FF00'))), ior(iand(ishft(c, -16), 255), ishft(-1, 24)))
  end function
  subroutine card_open(rate, frames, tape, found)
    integer, intent(in) :: rate, frames
    integer(2), pointer, intent(out) :: tape(:, :)
    logical, intent(out) :: found
    tape => tape_memory; found = rate > 0 .and. frames == 8192
  end subroutine
  integer function card_position(frames)
    integer, intent(in) :: frames
    card_position = iand(js_card(), frames - 1)
  end function
end module
