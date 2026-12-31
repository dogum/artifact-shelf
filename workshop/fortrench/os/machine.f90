! FORTRENCH - the machine layer. Talks to a bare PC: ports, interrupts, timer, keyboard, touch, screen.
! There is no assembly file. The few CPU instructions Fortran has no word for are kept as numbers in
! Fortran arrays, and called by pointing a procedure pointer at the array.
module machine
  use iso_c_binding, only: c_int32_t, c_int64_t, c_float, c_loc, c_ptr, c_funptr, c_null_ptr, c_null_funptr, &
    c_f_pointer, c_f_procpointer
  implicit none
  integer, parameter :: i4 = c_int32_t, i8 = c_int64_t, r4 = c_float, r8 = 8

  ! The first bytes a PC boot loader sees: the multiboot signature, then code that sets up a stack,
  ! switches on the maths unit and jumps to kmain at address 0x101000.
  integer(i4), bind(C, name='boot') :: boot(13) = [ &
    int(z'1BADB002'), int(z'00000000'), int(z'E4524FFE'), int(z'000000BC'), int(z'006A5303'), &
    int(z'83C0200F'), int(z'C883FBE0'), int(z'C0220F02'), int(z'0DE0200F'), int(z'00000600'), &
    int(z'DBE0220F'), int(z'1000B8E3'), int(z'E0FF0010')]
  integer(i4), target :: k_out8(3) = [int(z'0424548B'), int(z'0824448B'), int(z'9090C3EE')]       ! out dx, al
  integer(i4), target :: k_out16(3) = [int(z'0424548B'), int(z'0824448B'), int(z'90C3EF66')]      ! out dx, ax
  integer(i4), target :: k_out32(3) = [int(z'0424548B'), int(z'0824448B'), int(z'9090C3EF')]      ! out dx, eax
  integer(i4), target :: k_in8(2) = [int(z'0424548B'), int(z'C3ECC031')]                          ! in al, dx
  integer(i4), target :: k_in16(3) = [int(z'0424548B'), int(z'ED66C031'), int(z'909090C3')]       ! in ax, dx
  integer(i4), target :: k_in32(2) = [int(z'0424548B'), int(z'9090C3ED')]                         ! in eax, dx
  integer(i4), target :: k_ticks(1) = [int(z'90C3310F')]                                          ! rdtsc
  integer(i4), target :: k_idle(1) = [int(z'C3FAF4FB')]                                           ! sti, hlt, cli
  integer(i4), target :: k_idt(2) = [int(z'0424448B'), int(z'C318010F')]                          ! lidt
  integer(i4), target :: k_gdt(6) = [int(z'0424448B'), int(z'6610010F'), int(z'8E0010B8'), &      ! lgdt
    int(z'8EC08ED8'), int(z'086A59D0'), int(z'9090CB51')]
  integer(i4), target :: k_irq(2) = [int(z'E620B050'), int(z'90CF5820')]                          ! acknowledge, iret
  integer(i4), target :: k_fault(3) = [int(z'03F8BA66'), int(z'FAEE21B0'), int(z'90FCEBF4')]      ! print !, stop
  integer(i4), target :: k_cpuid(7) = [int(z'448B5753'), int(z'7C8B0C24'), int(z'C9311024'), &    ! cpuid
    int(z'0789A20F'), int(z'89045F89'), int(z'5789084F'), int(z'C35B5F0C')]
  abstract interface
    subroutine out_t(port, v) bind(C)
      import
      integer(i4), value :: port, v
    end subroutine
    integer(i4) function in_t(port) bind(C)
      import
      integer(i4), value :: port
    end function
    integer(i8) function ticks_t() bind(C)
      import
    end function
    subroutine idle_t() bind(C)
    end subroutine
    subroutine load_t(table) bind(C)
      import
      type(c_ptr), value :: table
    end subroutine
    subroutine cpuid_t(leaf, regs) bind(C)
      import
      integer(i4), value :: leaf
      integer(i4) :: regs(4)
    end subroutine
  end interface
  procedure(out_t), pointer :: out8, out16, out32
  procedure(in_t), pointer :: in8, in16, in32
  procedure(ticks_t), pointer :: ticks
  procedure(idle_t), pointer :: idle
  procedure(load_t), pointer :: load_idt, load_gdt
  procedure(cpuid_t), pointer :: cpuid

  integer(i4), target, save :: gdt(6), idt(2, 0:47), table(2)
  integer(i4), pointer :: screen(:, :) => null()
  real(r8) :: ticks_per_second = 1e9_r8
  integer(i8) :: boot_ticks = 0
  integer :: memory_mb = 0
  character(48) :: cpu_name = ' '
  character(16), parameter :: card_name = 'Sound Blaster 16'
  integer, parameter :: ss = 1                 ! screen pixels per unit of the design; the browser version uses 2
  real(r8), parameter :: slice = 0.022_r8      ! how long the newborn AI may study in each frame

  ! what the player is doing
  integer :: touch_x = 0, touch_y = 0         ! where the finger is, in screen pixels
  logical :: touching = .false., tapped = .false.   ! finger down now; finger went down since the last frame
  logical :: key(0:127) = .false., pressed(0:127) = .false.
  integer :: packet(5) = 0, packet_n = 0
contains
  ! ---------- start-up ----------
  subroutine machine_start(info)
    integer(i4), intent(in) :: info            ! address of the boot loader's notes
    integer(i4), pointer :: notes(:)
    integer :: i, a, r(4)
    call c_f_procpointer(transfer(c_loc(k_out8), c_null_funptr), out8)
    call c_f_procpointer(transfer(c_loc(k_out16), c_null_funptr), out16)
    call c_f_procpointer(transfer(c_loc(k_out32), c_null_funptr), out32)
    call c_f_procpointer(transfer(c_loc(k_in8), c_null_funptr), in8)
    call c_f_procpointer(transfer(c_loc(k_in16), c_null_funptr), in16)
    call c_f_procpointer(transfer(c_loc(k_in32), c_null_funptr), in32)
    call c_f_procpointer(transfer(c_loc(k_ticks), c_null_funptr), ticks)
    call c_f_procpointer(transfer(c_loc(k_idle), c_null_funptr), idle)
    call c_f_procpointer(transfer(c_loc(k_idt), c_null_funptr), load_idt)
    call c_f_procpointer(transfer(c_loc(k_gdt), c_null_funptr), load_gdt)
    call c_f_procpointer(transfer(c_loc(k_cpuid), c_null_funptr), cpuid)
    boot_ticks = ticks()
    call c_f_pointer(transfer(info, c_null_ptr), notes, [3])
    memory_mb = notes(3) / 1024 + 1
    if (memory_mb < 16) memory_mb = 16 + (rtc_raw(int(z'35')) * 256 + rtc_raw(int(z'34'))) / 16   ! ask the clock chip instead

    ! memory segments: one flat 4 GB code segment and one flat 4 GB data segment
    gdt = [0, 0, 65535, int(z'00CF9A00'), 65535, int(z'00CF9200')]
    table = pointer_words(transfer(c_loc(gdt), 1), 23)
    call load_gdt(c_loc(table))
    ! interrupts: 0-31 are CPU faults, 32-47 are devices
    do i = 0, 47
      a = transfer(c_loc(k_fault), 1)
      if (i >= 32) a = transfer(c_loc(k_irq), 1)
      idt(1, i) = ior(iand(a, 65535), ishft(8, 16))
      idt(2, i) = ior(iand(a, not(65535)), int(z'8E00'))
    end do
    table = pointer_words(transfer(c_loc(idt), 1), 383)
    call load_idt(c_loc(table))
    call out8(int(z'20'), int(z'11')); call out8(int(z'A0'), int(z'11'))   ! interrupt controllers: devices start at 32
    call out8(int(z'21'), 32); call out8(int(z'A1'), 40)
    call out8(int(z'21'), 4); call out8(int(z'A1'), 2)
    call out8(int(z'21'), 1); call out8(int(z'A1'), 1)
    call out8(int(z'21'), int(z'FE')); call out8(int(z'A1'), int(z'FF'))   ! listen to the timer only

    ! serial port: carries touches in, and log messages out
    call out8(int(z'3F9'), 0); call out8(int(z'3FB'), 128); call out8(int(z'3F8'), 1); call out8(int(z'3F9'), 0)
    call out8(int(z'3FB'), 3); call out8(int(z'3FA'), 199); call out8(int(z'3FC'), 3)

    call calibrate()
    call cpuid(int(z'80000000'), r)
    if (r(1) < 0 .and. r(1) >= int(z'80000004')) then
      do i = 0, 2
        call cpuid(int(z'80000002') + i, r)
        cpu_name(16*i+1:16*i+16) = transfer(r, cpu_name(1:16))
      end do
    else
      call cpuid(0, r)
      cpu_name = transfer([r(2), r(4), r(3)], cpu_name(1:12))
    end if
  end subroutine
  function pointer_words(address, limit) result(w)   ! the odd 6-byte format the CPU wants
    integer, intent(in) :: address, limit
    integer :: w(2)
    w = [ior(limit, ishft(address, 16)), ishft(address, -16)]
  end function

  subroutine calibrate()                       ! time the CPU's clock against the PC's 1.193182 MHz timer
    integer :: a, b
    integer(i8) :: t
    call out8(int(z'43'), int(z'34')); call out8(int(z'40'), 0); call out8(int(z'40'), 0)
    a = timer_count(); t = ticks()
    do
      b = iand(a - timer_count(), 65535)
      if (b > 23864) exit                      ! 20 milliseconds
    end do
    ticks_per_second = real(ticks() - t, r8) * 1193182 / b
    call out8(int(z'43'), int(z'34'))          ! from now on, interrupt 250 times a second
    call out8(int(z'40'), iand(4773, 255)); call out8(int(z'40'), ishft(4773, -8))
  end subroutine
  integer function timer_count()
    call out8(int(z'43'), 0)
    timer_count = in8(int(z'40'))
    timer_count = timer_count + ishft(in8(int(z'40')), 8)
  end function

  ! ---------- time ----------
  real(r8) function seconds()                  ! since boot
    seconds = real(ticks() - boot_ticks, r8) / ticks_per_second
  end function
  subroutine wait_until(t)                     ! rest the CPU rather than spin
    real(r8), intent(in) :: t
    do while (seconds() < t)
      if (t - seconds() > 0.004_r8) call idle()
    end do
  end subroutine
  subroutine clock(h, m, s)
    integer, intent(out) :: h, m, s
    h = rtc(4); m = rtc(2); s = rtc(0)
  end subroutine
  integer function rtc(i)                      ! the battery clock stores decimal digits in hex
    integer, intent(in) :: i
    rtc = rtc_raw(i)
    rtc = ishft(rtc, -4) * 10 + iand(rtc, 15)
  end function
  integer function rtc_raw(i)
    integer, intent(in) :: i
    call out8(int(z'70'), i)
    rtc_raw = in8(int(z'71'))
  end function

  ! ---------- input ----------
  subroutine read_input()
    integer :: c, i
    tapped = .false.; pressed = .false.
    do i = 1, 64                               ! keyboard
      c = in8(int(z'64'))
      if (iand(c, 1) == 0) exit
      if (iand(c, 32) /= 0) then
        c = in8(int(z'60')); cycle             ! mouse byte: ignore
      end if
      c = in8(int(z'60'))
      if (c >= 128) then
        key(iand(c, 127)) = .false.
      else
        if (.not. key(c)) pressed(c) = .true.
        key(c) = .true.
      end if
    end do
    do i = 1, 400                              ! touch: 5-byte packets, the first byte is above 127
      if (iand(in8(int(z'3FD')), 1) == 0) exit
      c = in8(int(z'3F8'))
      if (c >= 128) packet_n = 0
      if (packet_n < 5) then
        packet_n = packet_n + 1; packet(packet_n) = c
      end if
      if (packet_n == 5) then
        packet_n = 6
        touch_x = packet(2) * 128 + packet(3); touch_y = packet(4) * 128 + packet(5)
        if (packet(1) == 129 .and. .not. touching) tapped = .true.
        touching = packet(1) /= 128
      end if
    end do
  end subroutine
  subroutine log(text)                         ! goes out of the serial port
    character(*), intent(in) :: text
    integer :: i
    do i = 1, len(text)
      call out8(int(z'3F8'), iachar(text(i:i)))
    end do
    call out8(int(z'3F8'), 10)
  end subroutine

  ! ---------- screen ----------
  subroutine open_screen(w, h)
    integer, intent(in) :: w, h
    integer :: d, a, bar
    bar = 0
    do d = 0, 31                               ! ask every slot on the PCI bus whether it's the graphics card
      a = ior(ishft(1, 31), ishft(d, 11))
      call out32(int(z'CF8'), a)
      if (in32(int(z'CFC')) /= int(z'11111234')) cycle
      call out32(int(z'CF8'), ior(a, 16))
      bar = iand(in32(int(z'CFC')), not(15))
    end do
    call display(4, 0); call display(1, w); call display(2, h); call display(3, 32); call display(4, 65)
    call c_f_pointer(transfer(bar, c_null_ptr), screen, [w, h])
  end subroutine
  elemental integer function wire(c)           ! how this screen wants its colours: already right
    integer, intent(in) :: c
    wire = c
  end function
  subroutine display(register, v)
    integer, intent(in) :: register, v
    call out16(int(z'1CE'), register); call out16(int(z'1CF'), v)
  end subroutine

  ! ---------- sound card: a Sound Blaster 16, from 1992 ----------
  subroutine card_open(rate, frames, tape, found)   ! play the memory at address 0x80000 round and round
    integer, intent(in) :: rate, frames
    integer(2), pointer, intent(out) :: tape(:, :)
    logical, intent(out) :: found
    integer :: i, n
    call c_f_pointer(transfer(int(z'80000'), c_null_ptr), tape, [2, frames])
    tape = 0; found = .false.
    call out8(int(z'226'), 1)                  ! reset the card, then wait for it to answer AA
    do i = 1, 200
      n = in8(int(z'226'))
    end do
    call out8(int(z'226'), 0)
    do i = 1, 20000
      if (iand(in8(int(z'22E')), 128) == 0) cycle
      if (in8(int(z'22A')) == int(z'AA')) then
        found = .true.; exit
      end if
    end do
    if (.not. found) return
    call out8(int(z'D4'), 5)                   ! memory channel 5: feed the card, starting again at the end
    call out8(int(z'D8'), 0); call out8(int(z'D6'), int(z'59'))
    call out8(int(z'C4'), 0); call out8(int(z'C4'), 0); call out8(int(z'8B'), 8)
    call out8(int(z'C6'), iand(frames * 2 - 1, 255)); call out8(int(z'C6'), ishft(frames * 2 - 1, -8))
    call out8(int(z'D4'), 1)
    call tell(int(z'D1')); call tell(int(z'41')); call tell(ishft(rate, -8)); call tell(iand(rate, 255))
    call tell(int(z'B6')); call tell(int(z'30'))   ! 16-bit, stereo, repeat
    call tell(iand(frames - 1, 255)); call tell(ishft(frames - 1, -8))
  end subroutine
  subroutine tell(b)                           ! send one byte to the sound card
    integer, intent(in) :: b
    integer :: i
    do i = 1, 10000
      if (iand(in8(int(z'22C')), 128) == 0) exit
    end do
    call out8(int(z'22C'), b)
  end subroutine
  integer function card_position(frames)       ! which frame of sound the card is up to
    integer, intent(in) :: frames
    integer :: n
    call out8(int(z'D8'), 0)
    n = in8(int(z'C6')); n = n + ishft(in8(int(z'C6')), 8)
    card_position = iand((frames * 2 - 1 - n) / 2, frames - 1)
  end function
end module
