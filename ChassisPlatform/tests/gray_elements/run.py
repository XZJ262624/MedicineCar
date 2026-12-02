"""Build the host simulator and replay gray tracking samples on Windows x64."""
import ctypes
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile


def build_simulator():
    if not __debug__:
        raise SystemExit("Rerun without Python optimization (-O) to enable test assertions.")
    if sys.platform != "win32" or ctypes.sizeof(ctypes.c_void_p) != 8:
        raise SystemExit("Use 64-bit Python on Windows with the x64 MSVC tools.")
    compiler = shutil.which("cl.exe")
    if not compiler:
        raise SystemExit("Start from an x64 Native Tools shell with cl.exe on PATH.")
    tests = Path(__file__).resolve().parent
    project = tests.parents[1]
    root = Path.cwd().resolve()
    if root not in (project, project.parent):
        raise SystemExit("Start in the CCS project or its enclosing checkout directory.")

    temp = root / ".tmp"
    if temp.exists() and temp.lstat().st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT:
        raise SystemExit("The checkout .tmp directory must be a real directory.")
    temp.mkdir(exist_ok=True)
    build = Path(tempfile.mkdtemp(prefix="gray-elements-", dir=temp))
    env = dict(os.environ, TEMP=str(build), TMP=str(build), TMPDIR=str(build))
    subprocess.run(
        [compiler, "/nologo", "/utf-8", "/std:c11", "/c", "/Zl", "/GS-", "/W3",
         f"/I{tests / 'stubs'}", f"/I{project / 'Hardware'}", "/Fogray.obj", str(tests / "host.c")],
        cwd=build, env=env, check=True,
    )
    subprocess.run(
        [str(Path(compiler).with_name("link.exe")), "/nologo", "/dll", "/noentry", "/nodefaultlib",
         "/incremental:no", "/implib:gray.lib", "/out:gray.dll", "gray.obj"],
        cwd=build, env=env, check=True,
    )
    return ctypes.CDLL(str(build / "gray.dll"))


firmware = build_simulator()
firmware.sim_tick.argtypes = [ctypes.POINTER(ctypes.c_ushort), ctypes.c_uint]
firmware.sim_count.restype = ctypes.c_uint
frame = ctypes.c_ushort * 16
NONE, LEFT, RIGHT, JUNC = tuple(firmware.sim_enum(i) for i in range(4))
ordinary = (1 << 7) | (1 << 8)
left7 = 0x007F
right7 = 0xFE00


def count():
    return firmware.sim_count()


def state():
    return (firmware.sim_current(), firmware.sim_last(), count())


def emit(mask, n=1, strength=700, ms=10):
    samples = frame(*(strength if mask & (1 << i) else 0 for i in range(16)))
    for _ in range(n):
        firmware.sim_tick(samples, ms)


def reset():
    firmware.sim_reset()
    assert state() == (NONE, NONE, 0)


def exhaustive():
    reset()
    for mask in range(65536):
        emit(mask)
        left, right = (mask & 255).bit_count(), (mask >> 8).bit_count()
        if left + right >= 13:
            element = JUNC
        elif left >= 7:
            element = LEFT
        elif right >= 7:
            element = RIGHT
        else:
            element = NONE
        expected = (element, left, right, (mask & 0x7E0).bit_count() >= 4, mask != 0)
        observed = (firmware.sim_current(), firmware.sim_left(), firmware.sim_right(),
                    firmware.sim_end(), firmware.sim_line())
        assert observed == expected, (hex(mask), observed, expected)


def threshold_and_time():
    reset()
    emit(0xFFFF, strength=699)
    assert {firmware.sim_strength(i) for i in range(16)} == {699}
    assert (firmware.sim_left(), firmware.sim_right(), state()) == (0, 0, (NONE, NONE, 0))
    emit(0xFFFF, strength=700, ms=9)
    assert state() == (NONE, NONE, 0)
    emit(0xFFFF, strength=700, ms=1)
    assert {firmware.sim_strength(i) for i in range(16)} == {700}
    assert state() == (JUNC, JUNC, 1)
    assert (firmware.sim_left(), firmware.sim_right(), firmware.sim_end(), firmware.sim_running()) == (8, 8, 1, 0)


def tilt_priority():
    reset()
    emit(right7, n=2)
    assert state() == (RIGHT, NONE, 0)
    emit(0xFF1F)
    assert state() == (JUNC, JUNC, 1)
    emit(left7, n=4)
    assert state() == (LEFT, JUNC, 1)


def confirmation_and_release():
    reset()
    emit(left7, n=2)
    emit(right7, n=2)
    assert state() == (RIGHT, NONE, 0)
    emit(right7)
    assert state() == (RIGHT, RIGHT, 1)
    emit(right7, n=300)
    emit(ordinary, n=2)
    emit(left7, n=3)
    assert state() == (LEFT, RIGHT, 1)
    emit(ordinary, n=3)
    assert state() == (NONE, RIGHT, 1)
    emit(left7, n=3)
    assert state() == (LEFT, LEFT, 2)
    emit(0xFFFF, n=4)
    assert state() == (JUNC, LEFT, 2)


def loss_interrupts():
    reset()
    emit(left7, n=2)
    emit(0, n=3)
    emit(left7, n=2)
    assert state() == (LEFT, NONE, 0)
    emit(left7)
    assert state() == (LEFT, LEFT, 1)
    emit(ordinary, n=2)
    emit(0, n=20)
    emit(ordinary, n=2)
    emit(right7, n=3)
    assert state() == (RIGHT, LEFT, 1)
    emit(ordinary, n=3)
    emit(right7, n=3)
    assert state() == (RIGHT, RIGHT, 2)


def calibration_interrupts():
    reset()
    emit(right7, n=2)
    firmware.sim_invalid()
    assert state() == (NONE, NONE, 0)
    assert (firmware.sim_left(), firmware.sim_right()) == (0, 0)
    emit(right7, n=2)
    assert count() == 0
    emit(right7)
    assert count() == 1
    emit(ordinary, n=2)
    firmware.sim_invalid()
    emit(ordinary, n=2)
    emit(left7, n=3)
    assert state() == (LEFT, RIGHT, 1)
    emit(ordinary, n=3)
    emit(left7, n=3)
    assert state() == (LEFT, LEFT, 2)


def toggle_and_init():
    reset()
    emit(0xFFFF)
    firmware.sim_enable(1)
    emit(0xFFFF, n=8)
    assert firmware.sim_running() and firmware.sim_left_target() > 0 and firmware.sim_right_target() > 0
    firmware.sim_enable(0)
    emit(0xFFFF, n=8)
    firmware.sim_enable(1)
    emit(0xFFFF, n=8)
    assert state() == (JUNC, JUNC, 1)
    reset()
    emit(0xFFFF)
    assert state() == (JUNC, JUNC, 1)


for case in (exhaustive, threshold_and_time, tilt_priority, confirmation_and_release,
             loss_interrupts, calibration_interrupts, toggle_and_init):
    case()
    print(case.__name__, "PASS")
print("All 65536 channel masks and 6 dynamic cases passed.")
