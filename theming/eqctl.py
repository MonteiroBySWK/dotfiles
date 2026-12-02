#!/usr/bin/env python3
"""eqctl.py — backend do popup de equalizador do Quickshell.

O DSP e os presets ficam no EasyEffects; este helper so conversa com o
socket local dele e guarda o estado que a UI mostra.

Socket: $XDG_RUNTIME_DIR/EasyEffectsServer
Estado: ~/.local/state/eq/state.json

Uso:
  eqctl.py status
  eqctl.py presets
  eqctl.py preset NOME
  eqctl.py set-band INDICE DB
  eqctl.py set-preamp DB
  eqctl.py bypass on|off
  eqctl.py apply
"""
import json
import os
import re
import shutil
import subprocess
import sys

FREQS = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
DEFAULT_PRESET = "Flat"
STATE_DIR = os.path.expanduser("~/.local/state/eq")
STATE_FILE = os.path.join(STATE_DIR, "state.json")
PRESET_DIR = os.path.expanduser("~/.config/easyeffects/output")
PRESET_TEMPLATE = os.path.expanduser(
    "~/.config/theming/easyeffects-quickshell-eq.json"
)
PRESETS_JSON = os.path.expanduser("~/.config/theming/eq-presets.json")
BASE = "output:equalizer:0"


def socket_path():
    runtime = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
    return os.path.join(runtime, "EasyEffectsServer")


def online():
    return os.path.exists(socket_path()) and bool(shutil_which("socat"))


def shutil_which(name):
    for d in os.environ.get("PATH", "").split(os.pathsep):
        p = os.path.join(d, name)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            return p
    return None


def send(command):
    """Manda um comando de texto pro socket. Retorna stdout ou None."""
    if not online():
        return None
    try:
        p = subprocess.run(
            ["socat", "-t", "1", "-", f"UNIX-CONNECT:{socket_path()}"],
            input=command + "\n",
            text=True,
            capture_output=True,
            timeout=2,
        )
        return p.stdout.strip()
    except Exception:
        return None


def ensure_preset():
    """Garante o preset flat no diretorio que o EasyEffects le."""
    os.makedirs(PRESET_DIR, exist_ok=True)
    dest = os.path.join(PRESET_DIR, "quickshell-eq.json")
    if not os.path.exists(dest) and os.path.exists(PRESET_TEMPLATE):
        shutil.copy2(PRESET_TEMPLATE, dest)


def default_state():
    return {
        "bands": [{"freq": f, "gain": 0.0} for f in FREQS],
        "preamp": 0.0,
        "bypass": False,
        "preset": DEFAULT_PRESET,
        "dirty": False,
    }


def load_state():
    try:
        with open(STATE_FILE, encoding="utf-8") as f:
            state = json.load(f)
        if not isinstance(state.get("bands"), list) or len(state["bands"]) != len(FREQS):
            raise ValueError
        state.setdefault("dirty", False)
        return state
    except Exception:
        state = default_state()
        save_state(state)
        return state


def save_state(state):
    os.makedirs(STATE_DIR, exist_ok=True)
    tmp = STATE_FILE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(state, f, indent=2)
        f.write("\n")
    os.replace(tmp, STATE_FILE)


def as_float(value, default=0.0):
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def query_bypass():
    raw = send("get_global_bypass")
    if raw in ("1", "2"):
        return raw == "1"
    return None


def query_preset():
    raw = send("get_last_loaded_preset:output")
    if raw:
        return raw.strip()
    return None


def apply_band(index, gain):
    # O EasyEffects trata os dois canais separadamente; o popup trabalha
    # com um ganho unico por banda e aplica nos dois.
    for side in ("left", "right"):
        send(f"set_property:{BASE}:{side}:band{index}Gain:{gain}")


def apply_state(state):
    for i, band in enumerate(state["bands"]):
        apply_band(i, as_float(band.get("gain")))
    send(f"set_property:{BASE}:outputGain:{as_float(state['preamp'])}")
    send(f"global_bypass:{1 if state['bypass'] else 0}")
    state["dirty"] = False
    save_state(state)


def preset_document(preamp, gains):
    def bands():
        return {
            f"band{i}": {
                "type": "Bell",
                "mode": "RLC (BT)",
                "slope": "x1",
                "solo": False,
                "mute": False,
                "gain": float(g),
                "frequency": float(f),
                "q": 0.7,
            }
            for i, (f, g) in enumerate(zip(FREQS, gains))
        }

    return {
        "input": {"plugins_order": []},
        "output": {
            "plugins_order": ["equalizer#0"],
            "equalizer#0": {
                "bypass": False,
                "input-gain": 0.0,
                "output-gain": float(preamp),
                "num-bands": 10,
                "split-channels": False,
                "balance": 0.0,
                "left": bands(),
                "right": bands(),
            },
        },
    }


def ensure_presets():
    """Cria os presets de genero no formato que o EasyEffects le.

    O arquivo eq-presets.json e a fonte de verdade; cada preset vira um
    JSON em ~/.config/easyeffects/output. Nao sobrescreve um preset que
    ja existe (para nao apagar ajustes manuais).
    """
    os.makedirs(PRESET_DIR, exist_ok=True)
    if not os.path.exists(PRESETS_JSON):
        return
    try:
        with open(PRESETS_JSON, encoding="utf-8") as f:
            data = json.load(f)
    except Exception:
        return
    for name, cfg in data.items():
        path = os.path.join(PRESET_DIR, name + ".json")
        if os.path.exists(path):
            continue
        gains = cfg.get("gains") or []
        if len(gains) != len(FREQS):
            continue
        doc = preset_document(as_float(cfg.get("preamp")), gains)
        with open(path, "w", encoding="utf-8") as f:
            json.dump(doc, f, indent=2)
            f.write("\n")


def cmd_status():
    state = load_state()
    if online():
        # Mudancas feitas com o EasyEffects offline ficam no estado com
        # dirty=true. Ao voltar, empurra antes de ler os valores reais.
        if state.get("dirty"):
            apply_state(state)
        for i, band in enumerate(state["bands"]):
            raw = send(f"get_property:{BASE}:left:band{i}Gain")
            try:
                band["gain"] = float(raw)
            except (TypeError, ValueError):
                pass
        raw = send(f"get_property:{BASE}:outputGain")
        try:
            state["preamp"] = float(raw)
        except (TypeError, ValueError):
            pass
        bypass = query_bypass()
        if bypass is not None:
            state["bypass"] = bypass
        preset = query_preset()
        if preset:
            state["preset"] = preset
        save_state(state)
    out = {
        "online": online(),
        "preset": state["preset"],
        "bypass": state["bypass"],
        "preamp": state["preamp"],
        "bands": state["bands"],
    }
    print(json.dumps(out, ensure_ascii=False))


def cmd_presets():
    names = []
    try:
        with open(PRESETS_JSON, encoding="utf-8") as f:
            names = list(json.load(f).keys())
    except Exception:
        names = []
    print(json.dumps({"presets": names, "current": load_state()["preset"]}))


def cmd_preset(name):
    try:
        with open(PRESETS_JSON, encoding="utf-8") as f:
            data = json.load(f)
    except Exception:
        data = {}
    cfg = data.get(name)
    if not cfg:
        raise SystemExit("preset inexistente")
    gains = cfg.get("gains") or []
    if len(gains) != len(FREQS):
        raise SystemExit("preset invalido")
    state = load_state()
    state["preset"] = name
    state["bands"] = [
        {"freq": f, "gain": max(-24.0, min(24.0, as_float(g)))}
        for f, g in zip(FREQS, gains)
    ]
    state["preamp"] = max(-24.0, min(24.0, as_float(cfg.get("preamp"))))
    state["bypass"] = False
    state["dirty"] = False
    save_state(state)
    apply_state(state)
    print(json.dumps({"ok": online(), "preset": name, "preamp": state["preamp"]}))


def cmd_set_band(index, gain):
    if not 0 <= index < len(FREQS):
        raise SystemExit("indice de banda invalido")
    gain = max(-24.0, min(24.0, as_float(gain)))
    state = load_state()
    state["bands"][index]["gain"] = gain
    save_state(state)
    apply_band(index, gain)
    print(json.dumps({"ok": online(), "index": index, "gain": gain}))


def cmd_set_preamp(db):
    db = max(-24.0, min(24.0, as_float(db)))
    state = load_state()
    state["preamp"] = db
    save_state(state)
    send(f"set_property:{BASE}:outputGain:{db}")
    print(json.dumps({"ok": online(), "preamp": db}))


def cmd_bypass(value):
    on = value in ("on", "1", "true", "yes")
    state = load_state()
    state["bypass"] = on
    save_state(state)
    send(f"global_bypass:{1 if on else 0}")
    print(json.dumps({"ok": online(), "bypass": on}))


def cmd_reset():
    state = load_state()
    for band in state["bands"]:
        band["gain"] = 0.0
    state["preamp"] = 0.0
    state["bypass"] = False
    state["preset"] = "Flat"
    state["dirty"] = False
    save_state(state)
    if online():
        for i in range(len(FREQS)):
            apply_band(i, 0.0)
        send(f"set_property:{BASE}:outputGain:0")
        send("global_bypass:0")
    print(json.dumps({"ok": online(), "bands": state["bands"], "preamp": 0.0}))


def cmd_apply():
    state = load_state()
    for i, band in enumerate(state["bands"]):
        apply_band(i, as_float(band.get("gain")))
    send(f"set_property:{BASE}:outputGain:{as_float(state['preamp'])}")
    send(f"global_bypass:{1 if state['bypass'] else 0}")
    print(json.dumps({"ok": online()}))


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    cmd = sys.argv[1]
    try:
        if cmd == "status":
            cmd_status()
        elif cmd == "presets":
            cmd_presets()
        elif cmd == "preset":
            cmd_preset(sys.argv[2])
        elif cmd == "set-band":
            cmd_set_band(int(sys.argv[2]), sys.argv[3])
        elif cmd == "set-preamp":
            cmd_set_preamp(sys.argv[2])
        elif cmd == "bypass":
            cmd_bypass(sys.argv[2])
        elif cmd == "reset":
            cmd_reset()
        elif cmd == "apply":
            cmd_apply()
        else:
            print(__doc__)
            return 2
    except IndexError:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
