"""Check the locked firmware ELF, startup copy range and linked interrupt vectors."""
from pathlib import Path
import struct
import subprocess
import sys

elf = Path(sys.argv[1])
binary = elf.with_suffix(".bin").read_bytes()
table = subprocess.check_output(["arm-none-eabi-nm", "--defined-only", str(elf)], text=True)
symbols = {}
for line in table.splitlines():
    fields = line.split()
    if len(fields) == 3:
        address, kind, name = fields
        symbols[name] = (int(address, 16), kind)

def require(condition, message):
    if not condition:
        raise SystemExit(message)

require("HAL_HRTIM_WaveformOutputStart" not in symbols, "Unexpected PWM enable routine")
require("systemStart" in symbols, "Missing application entry")
start = symbols["_sdata"][0]
end = symbols["_edata"][0]
load = symbols["_sidata"][0] - 0x08000000
require(0 <= load < load + end - start <= len(binary), "Invalid RAM copy range")
vectors = {"HRTIM1_Master_IRQHandler": 67, "HRTIM1_FLT_IRQHandler": 73,
           "FDCAN3_IT0_IRQHandler": 88, "TIM6_DAC_IRQHandler": 54}
for name, irq in vectors.items():
    address, kind = symbols[name]
    require(kind == "T", "Missing strong handler " + name)
    require(struct.unpack_from("<I", binary, 4 * (16 + irq))[0] == (address | 1), "Missing vector " + name)
    if name == "HRTIM1_Master_IRQHandler":
        require(0x20000000 <= start <= address < end <= 0x20020000, "Master handler outside copied RAM")
    print(name, hex(address))
print("PASS: application linked, ISR vectors present, no HRTIM output start routine")
