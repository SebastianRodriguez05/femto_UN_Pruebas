# Ensamblador mínimo RV32I + CSR (solo lo que usan los programas de prueba).
# Salida en el formato de objcopy -O verilog, la que lee spiflash.v con $readmemh.
# Uso: python3 rvasm.py programa.S > programa.hex
#      python3 rvasm.py programa.S programa.bin > programa.hex   (también el binario)
import re, sys
R = {f"x{i}": i for i in range(32)}
R.update(dict(zero=0, ra=1, sp=2, gp=3, tp=4, t0=5, t1=6, t2=7, s0=8, fp=8, s1=9))
R.update({f"a{i}": 10 + i for i in range(8)}); R.update({f"s{i}": 16 + i for i in range(2, 12)})
R.update(dict(t3=28, t4=29, t5=30, t6=31))
EQU = {}
CSR = dict(mstatus=0x300, mtvec=0x305, mepc=0x341, mcause=0x342)
def num(s):
    s = s.strip()
    if s in EQU: return EQU[s]
    if s.startswith("'") and s.endswith("'"): return ord(s[1:-1].encode().decode("unicode_escape"))
    if '<<' in s: a, b = s.split('<<'); return num(a) << num(b)
    if ' - ' in s: a, b = s.rsplit(' - ', 1); return num(a) - num(b)
    if ' + ' in s: a, b = s.rsplit(' + ', 1); return num(a) + num(b)
    return int(s, 0)
def I(op, rd, f3, rs1, imm): return ((imm & 0xFFF) << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op
def S(f3, rs1, rs2, imm): return (((imm >> 5) & 0x7F) << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | ((imm & 0x1F) << 7) | 0x23
def B(f3, rs1, rs2, off):
    return (((off >> 12) & 1) << 31) | (((off >> 5) & 0x3F) << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (((off >> 1) & 0xF) << 8) | (((off >> 11) & 1) << 7) | 0x63
def U(op, rd, imm20): return ((imm20 & 0xFFFFF) << 12) | (rd << 7) | op
def J(rd, off): return (((off >> 20) & 1) << 31) | (((off >> 1) & 0x3FF) << 21) | (((off >> 11) & 1) << 20) | (((off >> 12) & 0xFF) << 12) | (rd << 7) | 0x6F
def s32(v):
    v &= 0xFFFFFFFF; return v - (1 << 32) if v & 0x80000000 else v
def li_parts(v):
    v &= 0xFFFFFFFF; lo = v & 0xFFF; lo = lo - 0x1000 if lo >= 0x800 else lo
    hi = ((v - lo) >> 12) & 0xFFFFF
    return hi, lo
def expand(op, a):                 # pseudoinstrucciones -> número de palabras
    if op == "li":
        v = s32(num(a[1]))
        if -2048 <= v < 2048: return 1
        return 1 if li_parts(v)[1] == 0 else 2
    if op in ("call", "la"): return 2          # auipc + jalr / addi (sin relajación)
    return 1
def mem(arg):                      # "imm(reg)"
    m = re.match(r"(-?\w*)\((\w+)\)", arg); return (num(m.group(1)) if m.group(1) else 0), R[m.group(2)]
def assemble(src):
    lines, data, sec = [], [], "text"
    for raw in src.splitlines():
        l = raw.split("#")[0].strip()
        if not l: continue
        if l.startswith(".equ"):
            n, v = [x.strip() for x in l[4:].split(",")]; EQU[n] = num(v); continue
        if l.startswith(".section"):
            sec = "data" if "rodata" in l else "text"; continue
        if l.startswith(".") and ":" not in l: continue
        while ":" in l and not l.startswith(".asciz"):
            lab, l = l.split(":", 1)
            (lines if sec == "text" else data).append(("label", lab.strip())); l = l.strip()
        if l.startswith(".asciz"):
            txt = l.split('"', 1)[1].rsplit('"', 1)[0].encode().decode("unicode_escape")
            data.append(("bytes", txt.encode("latin-1") + b"\0")); continue
        if l:
            op, *rest = l.split(None, 1)
            args = [x.strip() for x in rest[0].split(",")] if rest else []
            lines.append((op, args))
    pc, labels = 0, {}
    for op, a in lines:
        if op == "label": labels[a] = pc
        else: pc += 4 * expand(op, a)
    dpc = pc
    for op, a in data:
        if op == "label": labels[a] = dpc
        else: dpc += len(a)
    out, pc = [], 0
    for op, a in lines:
        if op == "label": continue
        if op == "nop": w = [I(0x13, 0, 0, 0, 0)]
        elif op == "lui": w = [U(0x37, R[a[0]], num(a[1]))]
        elif op == "addi": w = [I(0x13, R[a[0]], 0, R[a[1]], num(a[2]))]
        elif op == "xori": w = [I(0x13, R[a[0]], 4, R[a[1]], num(a[2]))]
        elif op == "csrw": w = [I(0x73, 0, 1, R[a[1]], CSR[a[0]])]     # csrrw x0, csr, rs
        elif op == "csrs": w = [I(0x73, 0, 2, R[a[1]], CSR[a[0]])]     # csrrs x0, csr, rs
        elif op == "mret": w = [0x30200073]
        elif op == "jr": w = [I(0x67, 0, 0, R[a[0]], 0)]
        elif op == "andi": w = [I(0x13, R[a[0]], 7, R[a[1]], num(a[2]))]
        elif op == "mv": w = [I(0x13, R[a[0]], 0, R[a[1]], 0)]
        elif op == "add": w = [(R[a[2]] << 20) | (R[a[1]] << 15) | (R[a[0]] << 7) | 0x33]
        elif op == "sub": w = [(0x20 << 25) | (R[a[2]] << 20) | (R[a[1]] << 15) | (R[a[0]] << 7) | 0x33]
        elif op in ("slt", "xor", "or"):
            f3 = {"slt": 2, "xor": 4, "or": 6}[op]
            w = [(R[a[2]] << 20) | (R[a[1]] << 15) | (f3 << 12) | (R[a[0]] << 7) | 0x33]
        elif op == "li":
            v = s32(num(a[1])); rd = R[a[0]]
            if -2048 <= v < 2048: w = [I(0x13, rd, 0, 0, v)]
            else:
                hi, lo = li_parts(v); w = [U(0x37, rd, hi)] + ([I(0x13, rd, 0, rd, lo)] if lo else [])
        elif op in ("lw", "lbu"): off, rs = mem(a[1]); w = [I(0x03, R[a[0]], 2 if op == "lw" else 4, rs, off)]
        elif op == "sw": off, rs = mem(a[1]); w = [S(2, rs, R[a[0]], off)]
        elif op in ("beqz", "bnez"): w = [B(0 if op == "beqz" else 1, R[a[0]], 0, labels[a[1]] - pc)]
        elif op == "j": w = [J(0, labels[a[0]] - pc)]
        elif op == "call":
            hi, lo = li_parts(labels[a[0]] - pc); w = [U(0x17, 1, hi), I(0x67, 1, 0, 1, lo)]
        elif op == "ret": w = [I(0x67, 0, 0, 1, 0)]
        elif op in ("blt", "beq", "bne", "bge"):
            w = [B({"beq": 0, "bne": 1, "blt": 4, "bge": 5}[op], R[a[0]], R[a[1]], labels[a[2]] - pc)]
        elif op == "slli": w = [I(0x13, R[a[0]], 1, R[a[1]], num(a[2]))]
        elif op == "srli": w = [I(0x13, R[a[0]], 5, R[a[1]], num(a[2]))]
        elif op == "and": w = [(R[a[2]] << 20) | (R[a[1]] << 15) | (7 << 12) | (R[a[0]] << 7) | 0x33]
        elif op in ("lb", "lh", "lhu"): off, rs = mem(a[1]); w = [I(0x03, R[a[0]], {"lb": 0, "lh": 1, "lhu": 5}[op], rs, off)]
        elif op in ("sb", "sh"): off, rs = mem(a[1]); w = [S(0 if op == "sb" else 1, rs, R[a[0]], off)]
        elif op == "la":
            rd = R[a[0]]; hi, lo = li_parts(labels[a[1]] - pc); w = [U(0x17, rd, hi), I(0x13, rd, 0, rd, lo)]
        else: raise SystemExit(f"instrucción no soportada: {op}")
        out += w; pc += 4 * len(w)
    b = b"".join(x.to_bytes(4, "little") for x in out) + b"".join(a for op, a in data if op == "bytes")
    assemble.bin = b
    rows = [" ".join(f"{c:02X}" for c in b[i:i + 16]) for i in range(0, len(b), 16)]
    return "@00000000\n" + "\n".join(rows) + "\n"
if __name__ == "__main__":
    sys.stdout.write(assemble(open(sys.argv[1]).read()))
    if len(sys.argv) > 2: open(sys.argv[2], "wb").write(assemble.bin)
