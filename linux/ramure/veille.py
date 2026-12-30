"""Le raccourci de la saisie éclair sous Windows.

Personne n'y joue le rôle de GNOME : un guetteur minuscule, sans Qt, attend la touche et appelle Ramure, ouverte ou non.
Il n'existe que si un raccourci est choisi, et repart avec la session (clé Run de l'utilisateur)."""
import ctypes
import json
import os
import subprocess
import threading
import time
import winreg
from ctypes import wintypes as W

from .system import command, let_front, socket_path

COMBOS = [("Ctrl+Alt+I", "ctrl+alt+i"), ("Ctrl+Alt+Espace", "ctrl+alt+space"), ("Win+Alt+I", "win+alt+i")]
MODS = {"alt": 1, "ctrl": 2, "shift": 4, "win": 8}
RUN, VALUE = r"Software\Microsoft\Windows\CurrentVersion\Run", "Ramure saisie éclair"
STOP = "Local\\Ramure-veille"
NOREPEAT, WM_HOTKEY, ALREADY = 0x4000, 0x0312, 183

_k, _u = ctypes.WinDLL("kernel32", use_last_error=True), ctypes.WinDLL("user32", use_last_error=True)
_k.CreateEventW.argtypes, _k.CreateEventW.restype = (W.LPVOID, W.BOOL, W.BOOL, W.LPCWSTR), W.HANDLE
_k.OpenEventW.argtypes, _k.OpenEventW.restype = (W.DWORD, W.BOOL, W.LPCWSTR), W.HANDLE
_k.SetEvent.argtypes = _k.CloseHandle.argtypes = (W.HANDLE,)
_u.RegisterHotKey.argtypes, _u.UnregisterHotKey.argtypes = (W.HWND, ctypes.c_int, W.UINT, W.UINT), (W.HWND, ctypes.c_int)
_u.PeekMessageW.argtypes = (ctypes.POINTER(W.MSG), W.HWND, W.UINT, W.UINT, W.UINT)
_u.MsgWaitForMultipleObjects.argtypes, _u.MsgWaitForMultipleObjects.restype = (W.DWORD, ctypes.POINTER(W.HANDLE), W.BOOL, W.DWORD, W.DWORD), W.DWORD


def _grab(binding):
    *mods, key = binding.split("+")
    return bool(_u.RegisterHotKey(None, 1, sum(MODS[m] for m in mods) | NOREPEAT, 0x20 if key == "space" else ord(key.upper())))

def _call():
    """Ramure ouverte répond tout de suite par son tuyau ; sinon on la lance."""
    let_front()
    try:
        with open(rf"\\.\pipe\{socket_path()}", "r+b", buffering=0) as f:
            f.write(json.dumps({"files": [], "eclair": True}).encode() + b"\n")
            try: f.read(1)  # Ramure raccroche quand elle a lu.
            except OSError: pass
    except OSError: _spawn("--eclair")

def _spawn(*a):
    subprocess.Popen([*command(), *a], creationflags=subprocess.CREATE_NO_WINDOW, close_fds=True, cwd=os.path.expanduser("~"),
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env={**os.environ, "PYINSTALLER_RESET_ENVIRONMENT": "1"})

def watch(binding):
    """Le guetteur lui-même : ramure --veille ctrl+alt+i"""
    if binding not in dict((b, n) for n, b in COMBOS): return 2
    stop = _k.CreateEventW(None, True, False, STOP)
    if not stop or ctypes.get_last_error() == ALREADY: return 0
    if not _grab(binding): return 1
    m, one = W.MSG(), (W.HANDLE * 1)(stop)
    while _u.MsgWaitForMultipleObjects(1, one, False, 0xFFFFFFFF, 0x04FF) == 1:
        while _u.PeekMessageW(ctypes.byref(m), None, 0, 0, 1):
            if m.message == WM_HOTKEY: threading.Thread(target=_call, daemon=True).start()
    _u.UnregisterHotKey(None, 1)
    return 0


def alive():
    h = _k.OpenEventW(2, False, STOP)
    if h: _k.CloseHandle(h)
    return bool(h)
def stop():
    """Congédie le guetteur, et attend qu'il soit parti."""
    h = _k.OpenEventW(2, False, STOP)
    if h: _k.SetEvent(h); _k.CloseHandle(h)
    for _ in range(40):
        if not alive(): return True
        time.sleep(0.05)
    return False

def hotkey():
    """Le raccourci choisi, « » s'il n'y en a pas."""
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, RUN) as k: b = winreg.QueryValueEx(k, VALUE)[0].split()[-1]
    except (OSError, IndexError): return ""
    return b if b in [b for _, b in COMBOS] else ""

def _note(binding):
    with winreg.CreateKey(winreg.HKEY_CURRENT_USER, RUN) as k:
        if binding: winreg.SetValueEx(k, VALUE, 0, winreg.REG_SZ, subprocess.list2cmdline([*command(), "--veille", binding]))
        else:
            try: winreg.DeleteValue(k, VALUE)
            except FileNotFoundError: pass

def set_hotkey(binding, _command=None):
    """Faux si une autre app tient déjà ces touches ; l'ancien raccourci reste alors en place."""
    old = hotkey()
    try:
        if not stop(): return False
        if binding:
            if not _grab(binding):
                if old: _spawn("--veille", old)
                return False
            _u.UnregisterHotKey(None, 1)
        _note(binding)
        if binding: _spawn("--veille", binding)
        return True
    except OSError: return False

def ensure():
    """Au départ de l'app : le guetteur est là, et la clé pointe vers cette copie de Ramure."""
    b = hotkey()
    if not b: return
    try:
        _note(b)
        if not alive(): _spawn("--veille", b)
    except OSError: pass
