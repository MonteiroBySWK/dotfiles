#!/usr/bin/env python3
"""Aplica o color scheme Breeze (claro/escuro) no ~/.config/kdeglobals.

`plasma-apply-colorscheme` exige uma sessao Plasma; no Hyprland ele nao
escreve. Apps KDE (Dolphin, Ark, Gwenview) leem as secoes [Colors:*] e
[WM] do kdeglobals, entao copiamos esses blocos do .colors do Breeze.
As demais secoes do arquivo ficam intactas.

Uso: kde-colors.py dark|light
"""
import os
import sys

mode = sys.argv[1] if len(sys.argv) > 1 else "dark"
if mode not in ("dark", "light"):
    sys.exit(2)

scheme_file = (
    "/usr/share/color-schemes/BreezeDark.colors"
    if mode == "dark"
    else "/usr/share/color-schemes/BreezeLight.colors"
)
kdeglobals_file = os.path.expanduser("~/.config/kdeglobals")

TARGET_PREFIXES = ("[Colors:", "[WM]")


def blocks(text):
    """Divide o INI em (header, linhas), preservando o header exato.

    Nao usamos configparser: o formato do KDE tem headers compostos como
    [Colors:Header][Inactive], que o parser padrao nao entende.
    """
    out = []
    cur = None
    buf = []
    for line in text.splitlines():
        if line.startswith("[") and line.rstrip().endswith("]"):
            if cur is not None:
                out.append((cur, buf))
            cur = line.strip()
            buf = []
        else:
            if cur is None:
                cur = ""
            buf.append(line)
    if cur is not None:
        out.append((cur, buf))
    return out


def set_key(lines, key, value):
    for i, line in enumerate(lines):
        stripped = line.strip()
        if stripped.startswith(key + "=") or stripped.startswith(key + " ="):
            indent = line[: len(line) - len(line.lstrip())]
            lines[i] = f"{indent}{key}={value}"
            return
    lines.append(f"{key}={value}")


with open(scheme_file, encoding="utf-8") as f:
    scheme = blocks(f.read())
with open(kdeglobals_file, encoding="utf-8") as f:
    target = blocks(f.read())

# Header -> indice no kdeglobals.
index = {header: i for i, (header, _) in enumerate(target)}

for header, lines in scheme:
    if not header.startswith(TARGET_PREFIXES):
        continue
    if header in index:
        target[index[header]] = (header, list(lines))
    else:
        target.append((header, list(lines)))

# Nome do scheme e LAF; alguns apps usam isso em vez dos blocos de cor.
for header, lines in target:
    if header == "[General]":
        set_key(lines, "ColorScheme", "BreezeDark" if mode == "dark" else "BreezeLight")
    elif header == "[KDE]":
        set_key(
            lines,
            "LookAndFeelPackage",
            "org.kde.breezedark.desktop" if mode == "dark" else "org.kde.breeze.desktop",
        )

with open(kdeglobals_file, "w", encoding="utf-8") as f:
    for header, lines in target:
        if header:
            f.write(header + "\n")
        for line in lines:
            f.write(line + "\n")

print(f"kdeglobals: {mode}")
