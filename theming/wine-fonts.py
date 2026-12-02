#!/usr/bin/env python3
"""Aplica fontes reais + smoothing seguro em um prefixo Wine/Proton/Bottles.

Uso:
    wine-fonts.py <prefixo> [<prefixo>...]

O que faz, por prefixo:
  - backup de user.reg/system.reg em ~/.local/state/wine-fontfix/<nome>/<ts>/
  - copia fontes reais (Tahoma/Arial/Times/Courier/Georgia) para
    drive_c/windows/Fonts, sem sobrescrever as que ja existem
  - HKCU\\Control Panel\\Desktop: FontSmoothing grayscale seguro
  - HKCU\\Software\\Wine\\Fonts: LogPixels=96
  - HKCU\\Software\\Wine\\Fonts\\Replacements: bitmap -> TrueType
  - HKLM FontSubstitutes: mesmos aliases

Nao mexe em apps rodando. Mudancas valem no proximo processo.
"""
import os
import re
import shutil
import sys
import time
from datetime import datetime

FONT_SOURCE = os.path.expanduser(
    "~/.local/share/Steam/steamapps/compatdata/0/pfx/drive_c/windows/Fonts"
)
STATE = os.path.expanduser("~/.local/state/wine-fontfix")

# Secoes no formato exato do arquivo (Wine escapa a barra).
DESKTOP = r"[Control Panel\\Desktop]"
WINE_FONTS = r"[Software\\Wine\\Fonts]"
REPLACEMENTS = r"[Software\\Wine\\Fonts\\Replacements]"
SUBSTITUTES = r"[Software\\Microsoft\\Windows NT\\CurrentVersion\\FontSubstitutes]"

DESKTOP_VALUES = {
    "FontSmoothing": '"2"',
    "FontSmoothingType": "dword:00000001",
    "FontSmoothingGamma": "dword:00000000",
    "FontSmoothingOrientation": "dword:00000001",
}
WINE_FONT_VALUES = {"LogPixels": "dword:00000060"}
REPLACEMENT_VALUES = {
    "System": '"Tahoma"',
    "MS Sans Serif": '"Tahoma"',
    "MS Shell Dlg": '"Tahoma"',
    "MS Shell Dlg 2": '"Tahoma"',
    "Small Fonts": '"Tahoma"',
    "Fixedsys": '"Courier New"',
    "Helv": '"Arial"',
    "Helvetica": '"Arial"',
    "Segoe UI": '"Noto Sans"',
}

HEADER_RE = re.compile(r"^(\[.*\])(?:\s+\d+)?$")


def parse_blocks(text):
    """Mantem os blocos na ordem; header None = preambulo."""
    blocks = []
    header = None
    body = []
    for line in text.splitlines():
        if HEADER_RE.match(line):
            if header is not None or body:
                blocks.append((header, body))
            header = line
            body = []
        else:
            body.append(line)
    blocks.append((header, body))
    return blocks


def header_name(line):
    return HEADER_RE.match(line).group(1) if line else None


def set_key(body, key, value):
    pat = re.compile(r'^\s*"' + re.escape(key) + r'"=')
    for i, line in enumerate(body):
        if pat.match(line):
            body[i] = f'"{key}"={value}'
            return True
    body.append(f'"{key}"={value}')
    return False


def ensure_section(blocks, name):
    for header, body in blocks:
        if header and header_name(header) == name:
            return body
    body = []
    blocks.append((f"{name} {int(time.time())}", body))
    return body


def apply_values(blocks, section, values):
    body = ensure_section(blocks, section)
    for key, value in values.items():
        set_key(body, key, value)


def dump_blocks(blocks):
    out = []
    for header, body in blocks:
        if header:
            out.append(header)
        out.extend(body)
    return "\n".join(out) + "\n"


def backup(path, name, timestamp):
    target = os.path.join(STATE, name, timestamp)
    os.makedirs(target, exist_ok=True)
    if os.path.exists(path):
        shutil.copy2(path, os.path.join(target, os.path.basename(path)))
    return target


def copy_fonts(prefix):
    dest = os.path.join(prefix, "drive_c", "windows", "Fonts")
    if not os.path.isdir(FONT_SOURCE) or not os.path.isdir(dest):
        return 0
    os.makedirs(dest, exist_ok=True)
    copied = 0
    for name in os.listdir(FONT_SOURCE):
        if not name.lower().endswith((".ttf", ".ttc", ".otf")):
            continue
        src = os.path.join(FONT_SOURCE, name)
        dst = os.path.join(dest, name)
        if os.path.exists(dst):
            continue
        shutil.copy2(src, dst)
        copied += 1
    return copied


def apply_prefix(prefix):
    user_reg = os.path.join(prefix, "user.reg")
    system_reg = os.path.join(prefix, "system.reg")
    if not os.path.exists(user_reg):
        print(f"pulado (sem user.reg): {prefix}")
        return False

    name = os.path.basename(prefix.rstrip("/")) or "wine"
    # Prefixos Proton se chamam todos "pfx"; usa o appid para o backup
    # nao colidir entre jogos aplicados no mesmo segundo.
    if name == "pfx":
        name = os.path.basename(os.path.dirname(prefix.rstrip("/"))) + "-pfx"
    timestamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    backup_dir = backup(user_reg, name, timestamp)
    backup(system_reg, name, timestamp)

    copied = copy_fonts(prefix)

    with open(user_reg, encoding="utf-8", newline="") as f:
        user_text = f.read()
    user_blocks = parse_blocks(user_text)
    apply_values(user_blocks, DESKTOP, DESKTOP_VALUES)
    apply_values(user_blocks, WINE_FONTS, WINE_FONT_VALUES)
    apply_values(user_blocks, REPLACEMENTS, REPLACEMENT_VALUES)
    with open(user_reg, "w", encoding="utf-8", newline="") as f:
        f.write(dump_blocks(user_blocks))

    if os.path.exists(system_reg):
        with open(system_reg, encoding="utf-8", newline="") as f:
            system_text = f.read()
        system_blocks = parse_blocks(system_text)
        apply_values(system_blocks, SUBSTITUTES, REPLACEMENT_VALUES)
        with open(system_reg, "w", encoding="utf-8", newline="") as f:
            f.write(dump_blocks(system_blocks))

    print(f"ok: {prefix} (fontes copiadas={copied}, backup={backup_dir})")
    return True


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    ok = 0
    for prefix in sys.argv[1:]:
        prefix = os.path.abspath(os.path.expanduser(prefix))
        if apply_prefix(prefix):
            ok += 1
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
