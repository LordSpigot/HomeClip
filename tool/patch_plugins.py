"""Small fixes to third-party Flutter plugins, applied after `flutter pub get`.

Run from the Flutter project folder (CI: `generated`):

    python tool/patch_plugins.py generated

Finds each plugin through .dart_tool/package_config.json, so it works with
any pub cache location. Every patch is anchored on the exact upstream text;
if a plugin version changes and the anchor is gone, the patch is skipped
with a warning instead of breaking the build.

1. tray_manager (Windows): the tray menu ("HomeClip öffnen / Jetzt
   synchronisieren / Beenden") opened with its lower edge at the mouse
   position, i.e. *inside* the taskbar, so the always-on-top taskbar covered
   the last entry. TPM_WORKAREA keeps the menu inside the screen's work
   area (above the taskbar, wherever the taskbar is), and the anchor point
   is clamped into the work area as well.
"""
import json
import sys
from pathlib import Path
from urllib.parse import urlparse, unquote


def warn(message: str) -> None:
    print(f'WARNING: {message}')


def package_dir(project: Path, name: str) -> Path | None:
    config = project / '.dart_tool' / 'package_config.json'
    if not config.exists():
        warn(f'{config} missing - run flutter pub get first')
        return None
    data = json.loads(config.read_text(encoding='utf-8'))
    for package in data.get('packages', []):
        if package.get('name') != name:
            continue
        uri = package['rootUri']
        if uri.startswith('file:'):
            path = unquote(urlparse(uri).path)
            # file:///C:/... -> /C:/... on Windows
            if len(path) > 2 and path[0] == '/' and path[2] == ':':
                path = path[1:]
            return Path(path)
        return (config.parent / uri).resolve()
    return None


TRAY_OLD = """  POINT cursorPos;
  GetCursorPos(&cursorPos);
  x = cursorPos.x;
  y = cursorPos.y;

  if (bringAppToFront) {
    SetForegroundWindow(hWnd);
  }
  TrackPopupMenu(hMenu, TPM_BOTTOMALIGN | TPM_LEFTALIGN, static_cast<int>(x),
                 static_cast<int>(y), 0, hWnd, NULL);"""

TRAY_NEW = """  POINT cursorPos;
  GetCursorPos(&cursorPos);
  x = cursorPos.x;
  y = cursorPos.y;

  // HomeClip patch: keep the menu out of the taskbar. The cursor sits on
  // the tray icon, i.e. inside the taskbar; aligning the menu's bottom edge
  // there let the (always on top) taskbar cover the last entry.
  MONITORINFO monitorInfo = {sizeof(MONITORINFO)};
  if (GetMonitorInfo(MonitorFromPoint(cursorPos, MONITOR_DEFAULTTONEAREST),
                     &monitorInfo)) {
    const RECT& work = monitorInfo.rcWork;
    if (x < work.left) x = work.left;
    if (x > work.right - 1) x = work.right - 1;
    if (y < work.top) y = work.top;
    if (y > work.bottom - 1) y = work.bottom - 1;
  }

  if (bringAppToFront) {
    SetForegroundWindow(hWnd);
  }
#ifndef TPM_WORKAREA
#define TPM_WORKAREA 0x10000L
#endif
  TrackPopupMenu(hMenu, TPM_BOTTOMALIGN | TPM_LEFTALIGN | TPM_WORKAREA,
                 static_cast<int>(x), static_cast<int>(y), 0, hWnd, NULL);"""


def patch_tray_manager(project: Path) -> None:
    root = package_dir(project, 'tray_manager')
    if root is None:
        warn('tray_manager not found, tray menu patch skipped')
        return
    source = root / 'windows' / 'tray_manager_plugin.cpp'
    if not source.exists():
        warn(f'{source} missing, tray menu patch skipped')
        return
    text = source.read_bytes().decode('utf-8')
    crlf = '\r\n' in text
    if crlf:
        text = text.replace('\r\n', '\n')
    if 'HomeClip patch: keep the menu out of the taskbar' in text:
        print('tray_manager: tray menu already kept above the taskbar')
        return
    if TRAY_OLD not in text:
        warn('tray_manager: popup code differs from 0.5.3, tray menu patch skipped')
        return
    text = text.replace(TRAY_OLD, TRAY_NEW, 1)
    if crlf:
        text = text.replace('\n', '\r\n')
    source.write_bytes(text.encode('utf-8'))
    print('tray_manager: tray menu kept above the taskbar (TPM_WORKAREA)')


if __name__ == '__main__':
    project = Path(sys.argv[1] if len(sys.argv) > 1 else '.')
    patch_tray_manager(project)
