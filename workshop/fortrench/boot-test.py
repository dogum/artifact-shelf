"""Boots the kernel on an empty PC in QEMU and waits for it to say, over the serial port, that it is ready and drawing.
    python3 boot-test.py target/fortrench.elf"""
import subprocess
import sys
import threading
import time

pc = subprocess.Popen(['qemu-system-i386', '-kernel', sys.argv[1], '-m', '64', '-vga', 'std', '-display', 'none',
                       '-serial', 'stdio', '-monitor', 'none', '-no-reboot'],
                      stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, text=True, encoding='latin1')
said = []
threading.Thread(target=lambda: [said.append(line.strip()) for line in pc.stdout], daemon=True).start()
end = time.time() + 90
while time.time() < end and pc.poll() is None and not any(line.startswith('fps') for line in said):
    time.sleep(0.2)
pc.kill()
print('\n'.join(said) or '(silence)')
if 'ready' not in said or not any(line.startswith('fps') for line in said) or any('!' in line for line in said):
    sys.exit('The kernel did not get as far as drawing.')
print('It boots.')
