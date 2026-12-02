"""Check the linked MSPM0 image without loading or flashing a board (stdlib only)."""
import json
from pathlib import Path
import struct

project = Path(__file__).resolve().parents[1]
firmware = project / "build" / "MedicineCar_ChassisPlatform.out"
data = firmware.read_bytes()
header = struct.unpack_from("<16sHHIIIIIHHHHHH", data)
assert header[0][:6] == b"\x7fELF\x01\x01", "Expected little-endian ELF32"
assert header[2] == 40, "Expected ARM machine"
raw_sections = [struct.unpack_from("<10I", data, header[6] + i * header[11])
                for i in range(header[12])]

def contents(section):
    return data[section[4]:section[4] + section[5]]

def string_at(table, offset):
    return table[offset:table.index(b"\0", offset)].decode("utf-8")

names = contents(raw_sections[header[13]])
sections = {string_at(names, s[0]): s for s in raw_sections}
symbols = {}
for section in raw_sections:
    if section[1] != 2:  # SHT_SYMTAB
        continue
    strings = contents(raw_sections[section[6]])
    for offset in range(section[4], section[4] + section[5], section[9]):
        name, value, size, info, other, index = struct.unpack_from("<IIIBBH", data, offset)
        symbols[string_at(strings, name)] = (value, size, info, index)

vectors = struct.unpack("<48I", contents(sections[".intvecs"]))
assert sections[".intvecs"][3] == 0, "Vector table must begin at flash address zero"
stack = sections[".stack"]
assert stack[5] == 2048 and vectors[0] == stack[3] + stack[5], "Stack layout mismatch"
assert 0x20200000 <= stack[3] < vectors[0] <= 0x20210000, "Stack must fit SRAM bank 0"
assert vectors[1] == symbols["Reset_Handler"][0], "Reset vector mismatch"
assert sections[".cinit"][5] > 0, "ROM image must include C initialization tables"
assert header[4] == symbols["_c_int00_noargs"][0], "Expected ROM C initialization entry"

handlers = {15: "SysTick_Handler", 29: "UART1_IRQHandler", 30: "UART4_IRQHandler",
            32: "TIMG0_IRQHandler", 36: "TIMG7_IRQHandler", 43: "UART7_IRQHandler"}
for vector, name in handlers.items():
    symbol = symbols[name]
    assert symbol[2] >> 4 == 1 and symbol[3] != 0, f"{name} must be a defined strong handler"
    assert vectors[vector] == symbol[0] and symbol[0] & 1, f"{name} vector mismatch"

for name in ("main", "Gray_Track_SetEnabled", "MotorControl_SetEnabled", "Gray_Track_Update",
             "g_lq_gray_end_marker_detected", "Delta_Target_Speed_Control"):
    assert name in symbols and symbols[name][3] != 0, f"Missing {name}"
assert not any("task" in name.lower() for name in symbols), "Old task symbols remain"
assert not any(name.startswith(("Chassis_", "Platform_")) for name in symbols), "Unwanted wrapper symbols remain"
print(json.dumps({"passed": True, "firmware": str(firmware), "stack_bytes": stack[5],
                  "rom_initialization": True, "application_interrupt_vectors": len(handlers),
                  "old_task_symbols": 0,
                  "scope": "Linked image checks; does not execute hardware behavior"}, indent=2))
