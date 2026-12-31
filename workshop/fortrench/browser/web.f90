! FORTRENCH - what the web page calls: start once, then one frame at a time.
module web
  use iso_c_binding, only: c_loc, c_ptr
  use station
  use sound, only: head
  implicit none
contains
  subroutine web_start() bind(C, name='web_start')
    call start_up(0_i4)
    before = seconds(); mark = before; place = at_home; going = -1
    call play(home_tune)
  end subroutine
  subroutine web_step() bind(C, name='web_step')
    call one_frame()
  end subroutine
  type(c_ptr) function web_screen() bind(C, name='web_screen')
    web_screen = c_loc(screen_memory)
  end function
  type(c_ptr) function web_tape() bind(C, name='web_tape')
    web_tape = c_loc(tape_memory)
  end function
  integer(i4) function web_head() bind(C, name='web_head')
    web_head = head
  end function
end module
