"""Patch fresh `flutter create` output for HomeClip v0.7.

* Networking: HomeClip uses the native platform DNS-SD/Bonjour APIs through
  package:nsd for peer discovery and TCP 45873 for encrypted masterless
  synchronization. No custom UDP broadcast or subnet scan is used.
* Branding (new in 0.6): app icons (Android adaptive + themed/monochrome,
  iOS light/dark/tinted, Windows .ico), light/dark splash screens, display
  name "HomeClip", Windows window title/size/minimum size.
* Platform polish (new in 0.7):
  - Android: predictive back gesture enabled (the theme already uses the
    predictive-back page transition, which needs the manifest flag), stable
    release signing from CI secrets so updates install over the old app.
  - Windows: single instance (a second start brings the running window to
    the front instead of failing to bind TCP 45873).

The branding files are pre-rendered under branding/platform/ (see
tool/branding/generate_icons.py) and are copied as an overlay, so CI needs no
image tooling. Every text patch is anchored on the exact Flutter template
content; if an anchor is missing the step is skipped with a warning instead of
breaking the build.
"""
from pathlib import Path
import plistlib
import re
import shutil
import sys

root = Path(sys.argv[1])
BRANDING = Path(__file__).resolve().parent.parent / 'branding' / 'platform'
APP_NAME = 'HomeClip'


IOS_MIN = '16.0'

WINDOWS_CLIPBOARD_HELPERS = r"""
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <shellapi.h>
#include <shlobj.h>

#include <cstdint>
#include <cstring>
#include <memory>
#include <string>
#include <variant>
#include <vector>

// HomeClip: clipboard for received files and pictures (0.13.1+).
namespace {

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> g_homeclip_clipboard;

bool HomeClipSetClipboard(UINT format, const void* data, size_t size) {
  HGLOBAL memory = ::GlobalAlloc(GMEM_MOVEABLE, size);
  if (memory == nullptr) return false;
  void* target = ::GlobalLock(memory);
  if (target == nullptr) {
    ::GlobalFree(memory);
    return false;
  }
  std::memcpy(target, data, size);
  ::GlobalUnlock(memory);
  if (::SetClipboardData(format, memory) == nullptr) {
    ::GlobalFree(memory);
    return false;
  }
  return true;  // the clipboard owns the memory now
}

std::wstring HomeClipWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  const int length = ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(),
                                           static_cast<int>(utf8.size()), nullptr, 0);
  std::wstring wide(static_cast<size_t>(length), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                        wide.data(), length);
  return wide;
}

const flutter::EncodableValue* HomeClipArg(const flutter::EncodableMap& args, const char* key) {
  const auto it = args.find(flutter::EncodableValue(std::string(key)));
  return it == args.end() ? nullptr : &it->second;
}

// Returns an empty string on success, otherwise a message for the user.
std::string HomeClipCopyToClipboard(HWND owner, const flutter::EncodableMap& args) {
  const auto* path_value = HomeClipArg(args, "path");
  const auto* path = path_value ? std::get_if<std::string>(path_value) : nullptr;
  if (path == nullptr || path->empty()) return "Kein Dateipfad";
  const auto* dib_value = HomeClipArg(args, "dib");
  const auto* dib = dib_value ? std::get_if<std::vector<uint8_t>>(dib_value) : nullptr;
  const auto* png_value = HomeClipArg(args, "png");
  const auto* png = png_value ? std::get_if<std::vector<uint8_t>>(png_value) : nullptr;

  // Another program may hold the clipboard for a moment.
  bool opened = false;
  for (int attempt = 0; attempt < 20 && !opened; ++attempt) {
    opened = ::OpenClipboard(owner) != FALSE;
    if (!opened) ::Sleep(25);
  }
  if (!opened) return "Die Zwischenablage ist gerade von einem anderen Programm belegt";
  ::EmptyClipboard();

  // File: DROPFILES header + double-NUL terminated wide path list.
  const std::wstring wide = HomeClipWide(*path);
  std::vector<uint8_t> drop(sizeof(DROPFILES) + (wide.size() + 2) * sizeof(wchar_t), 0);
  auto* header = reinterpret_cast<DROPFILES*>(drop.data());
  header->pFiles = sizeof(DROPFILES);
  header->fWide = TRUE;
  std::memcpy(drop.data() + sizeof(DROPFILES), wide.c_str(), wide.size() * sizeof(wchar_t));
  bool ok = HomeClipSetClipboard(CF_HDROP, drop.data(), drop.size());
  const DWORD copy_effect = 1;  // DROPEFFECT_COPY: Explorer copies, never moves
  HomeClipSetClipboard(::RegisterClipboardFormatW(L"Preferred DropEffect"),
                       &copy_effect, sizeof(copy_effect));

  // Picture: bitmap for Paint/Office/messengers, PNG for apps that prefer it.
  if (dib != nullptr && !dib->empty()) {
    ok = HomeClipSetClipboard(CF_DIB, dib->data(), dib->size()) && ok;
  }
  if (png != nullptr && !png->empty()) {
    HomeClipSetClipboard(::RegisterClipboardFormatW(L"PNG"), png->data(), png->size());
  }
  ::CloseClipboard();
  return ok ? std::string() : std::string("Die Zwischenablage konnte nicht gesetzt werden");
}

std::string HomeClipUtf8(const wchar_t* wide, size_t length) {
  if (length == 0) return std::string();
  const int size = ::WideCharToMultiByte(CP_UTF8, 0, wide, static_cast<int>(length),
                                         nullptr, 0, nullptr, nullptr);
  std::string utf8(static_cast<size_t>(size), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, wide, static_cast<int>(length), utf8.data(), size,
                        nullptr, nullptr);
  return utf8;
}

std::vector<uint8_t> HomeClipClipboardBytes(UINT format) {
  std::vector<uint8_t> bytes;
  HANDLE handle = ::GetClipboardData(format);
  if (handle == nullptr) return bytes;
  const SIZE_T size = ::GlobalSize(handle);
  const void* data = ::GlobalLock(handle);
  if (data != nullptr && size > 0) {
    const auto* begin = static_cast<const uint8_t*>(data);
    bytes.assign(begin, begin + size);
  }
  ::GlobalUnlock(handle);
  return bytes;
}

// 0.15+: what is in the clipboard besides text - copied files (Explorer)
// or a picture ("PNG" from browsers/Snipping Tool, otherwise CF_DIB).
flutter::EncodableMap HomeClipReadClipboard(HWND owner) {
  flutter::EncodableMap out;
  bool opened = false;
  for (int attempt = 0; attempt < 20 && !opened; ++attempt) {
    opened = ::OpenClipboard(owner) != FALSE;
    if (!opened) ::Sleep(25);
  }
  if (!opened) return out;
  out[flutter::EncodableValue("text")] =
      flutter::EncodableValue(::IsClipboardFormatAvailable(CF_UNICODETEXT) != FALSE);
  const UINT rtf = ::RegisterClipboardFormatW(L"Rich Text Format");
  const UINT csv = ::RegisterClipboardFormatW(L"Csv");
  out[flutter::EncodableValue("office")] = flutter::EncodableValue(
      ::IsClipboardFormatAvailable(rtf) != FALSE || ::IsClipboardFormatAvailable(csv) != FALSE);
  if (::IsClipboardFormatAvailable(CF_HDROP)) {
    flutter::EncodableList files;
    HANDLE handle = ::GetClipboardData(CF_HDROP);
    HDROP drop = static_cast<HDROP>(handle);
    if (drop != nullptr) {
      const UINT count = ::DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
      for (UINT i = 0; i < count; ++i) {
        const UINT length = ::DragQueryFileW(drop, i, nullptr, 0);
        std::wstring name(static_cast<size_t>(length) + 1, L'\0');
        ::DragQueryFileW(drop, i, name.data(), length + 1);
        files.push_back(flutter::EncodableValue(HomeClipUtf8(name.c_str(), length)));
      }
    }
    out[flutter::EncodableValue("files")] = flutter::EncodableValue(files);
  } else {
    const UINT png = ::RegisterClipboardFormatW(L"PNG");
    if (::IsClipboardFormatAvailable(png)) {
      out[flutter::EncodableValue("png")] =
          flutter::EncodableValue(HomeClipClipboardBytes(png));
    } else if (::IsClipboardFormatAvailable(CF_DIB)) {
      out[flutter::EncodableValue("dib")] =
          flutter::EncodableValue(HomeClipClipboardBytes(CF_DIB));
    }
  }
  ::CloseClipboard();
  return out;
}

bool HomeClipOpenUrl(const std::string& url) {
  if (url.rfind("http://", 0) != 0 && url.rfind("https://", 0) != 0) return false;
  const std::wstring wide = HomeClipWide(url);
  const auto result = reinterpret_cast<INT_PTR>(
      ::ShellExecuteW(nullptr, L"open", wide.c_str(), nullptr, nullptr, SW_SHOWNORMAL));
  return result > 32;
}

}  // namespace
"""

IOS_CLIPBOARD = """
/// HomeClip: puts a received file/picture on the pasteboard (0.13.1+).
final class HomeClipClipboard: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "homeclip/clipboard", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(HomeClipClipboard(), channel: channel)
  }

  private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

  private func endBackgroundTask() {
    if backgroundTask != .invalid {
      UIApplication.shared.endBackgroundTask(backgroundTask)
      backgroundTask = .invalid
    }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "openUrl":
      // 0.15+: links open in Safari / the default browser.
      guard let args = call.arguments as? [String: Any],
            let text = args["url"] as? String,
            let url = URL(string: text),
            url.scheme == "http" || url.scheme == "https" else {
        result(false)
        return
      }
      UIApplication.shared.open(url, options: [:]) { ok in result(ok) }
      return
    case "beginBackgroundTask":
      // 0.15+: a few more seconds after leaving the app, so a photo that was
      // just added still reaches the other devices.
      if backgroundTask == .invalid {
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "HomeClip-Sync") { [weak self] in
          self?.endBackgroundTask()
        }
      }
      result(true)
      return
    case "endBackgroundTask":
      endBackgroundTask()
      result(true)
      return
    case "copyFile":
      break
    default:
      result(FlutterMethodNotImplemented)
      return
    }
    guard let args = call.arguments as? [String: Any],
          let path = args["path"] as? String else {
      result(FlutterError(code: "clipboard", message: "Kein Pfad", details: nil))
      return
    }
    let name = args["name"] as? String
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        let url = URL(fileURLWithPath: path)
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let ext = ((name ?? "") as NSString).pathExtension.isEmpty
          ? url.pathExtension : ((name ?? "") as NSString).pathExtension
        let type = UTType(filenameExtension: ext) ?? .data
        var item: [String: Any] = [type.identifier: data]
        // Pictures in other formats (HEIC, WebP ...) also as JPEG, which
        // every app can paste.
        if type.conforms(to: .image), !type.conforms(to: .jpeg), !type.conforms(to: .png),
           let image = UIImage(data: data), let jpeg = image.jpegData(compressionQuality: 0.92) {
          item[UTType.jpeg.identifier] = jpeg
        }
        DispatchQueue.main.async {
          UIPasteboard.general.setItems([item], options: [:])
          result(true)
        }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "clipboard", message: error.localizedDescription, details: nil))
        }
      }
    }
  }
}
"""


def warn(message: str) -> None:
    print(f'WARNING: {message}')


def overlay(relative: str) -> int:
    """Copy branding/platform/<relative> over <root>/<relative>. Returns file count."""
    source = BRANDING / relative
    if not source.exists():
        warn(f'branding overlay {source} missing')
        return 0
    count = 0
    for file in source.rglob('*'):
        if file.is_file():
            target = root / relative / file.relative_to(source)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(file, target)
            count += 1
    return count


def patch_text(path: Path, old: str, new: str, label: str) -> bool:
    if not path.exists():
        warn(f'{label}: {path} not found')
        return False
    text = path.read_text(encoding='utf-8')
    if new in text:
        return True
    if old not in text:
        warn(f'{label}: anchor not found in {path.name}, skipped')
        return False
    path.write_text(text.replace(old, new, 1), encoding='utf-8')
    return True


# ---------------------------------------------------------------- Android --
manifest = root / 'android/app/src/main/AndroidManifest.xml'
if manifest.exists():
    text = manifest.read_text(encoding='utf-8')
    permissions = {
        'android.permission.INTERNET',
        'android.permission.ACCESS_NETWORK_STATE',
        'android.permission.ACCESS_WIFI_STATE',
        'android.permission.CHANGE_WIFI_MULTICAST_STATE',
    }
    missing = [p for p in sorted(permissions) if f'android:name="{p}"' not in text]
    if missing:
        end = text.find('>', text.find('<manifest'))
        if end < 0:
            raise RuntimeError('Invalid Android manifest')
        insertion = ''.join(
            f'\n    <uses-permission android:name="{p}" />' for p in missing
        )
        text = text[:end + 1] + insertion + text[end + 1:]
    # Launcher label: "HomeClip" instead of the lower-case project name.
    text = re.sub(r'android:label="[^"]*"', f'android:label="{APP_NAME}"', text, count=1)
    # Predictive back (Android 13+ preview, default on Android 15+): without
    # this flag PredictiveBackPageTransitionsBuilder in AppTheme never runs.
    if 'android:enableOnBackInvokedCallback' not in text:
        text, n = re.subn(r'<application\b', '<application\n        android:enableOnBackInvokedCallback="true"', text, count=1)
        if n == 0:
            warn('Android: <application> tag not found, predictive back not enabled')
    manifest.write_text(text, encoding='utf-8')

    # Keep target 36 for this private build. Android's new local-network runtime
    # permission applies to apps targeting 37+, while DNS-SD still uses the
    # native NSD stack here.
    gradle = root / 'android/app/build.gradle.kts'
    if gradle.exists():
        gradle_text = gradle.read_text(encoding='utf-8')
        gradle_text = gradle_text.replace(
            'targetSdk = flutter.targetSdkVersion',
            'targetSdk = 36',
        )
        # Stable release signature. Without it every CI run signs with a fresh
        # debug key, so Android refuses to install an update over the existing
        # app ("App nicht installiert") and the user has to uninstall – losing
        # all local entries. The keystore comes from GitHub secrets via
        # environment variables; without them the debug key is used as before.
        if 'HOMECLIP_KEYSTORE' not in gradle_text:
            signing = (
                '    signingConfigs {\n'
                '        create("homeclip") {\n'
                '            val keystore = System.getenv("HOMECLIP_KEYSTORE")\n'
                '            if (!keystore.isNullOrEmpty()) {\n'
                '                storeFile = file(keystore)\n'
                '                storePassword = System.getenv("HOMECLIP_KEYSTORE_PASSWORD")\n'
                '                keyAlias = System.getenv("HOMECLIP_KEY_ALIAS")\n'
                '                keyPassword = System.getenv("HOMECLIP_KEY_PASSWORD")\n'
                '            }\n'
                '        }\n'
                '    }\n\n'
                '    buildTypes {'
            )
            debug_signing = 'signingConfig = signingConfigs.getByName("debug")'
            if '    buildTypes {' in gradle_text and debug_signing in gradle_text:
                gradle_text = gradle_text.replace('    buildTypes {', signing, 1)
                gradle_text = gradle_text.replace(
                    debug_signing,
                    'signingConfig = if (System.getenv("HOMECLIP_KEYSTORE").isNullOrEmpty()) '
                    'signingConfigs.getByName("debug") else signingConfigs.getByName("homeclip")',
                    1,
                )
            else:
                warn('Android: build.gradle.kts layout differs, release signing not patched')
        # flutter_local_notifications needs core library desugaring.
        if 'isCoreLibraryDesugaringEnabled' not in gradle_text:
            marker = '        targetCompatibility = JavaVersion.VERSION_17\n'
            if marker in gradle_text:
                gradle_text = gradle_text.replace(
                    marker, marker + '        isCoreLibraryDesugaringEnabled = true\n', 1)
                gradle_text = gradle_text.rstrip() + (
                    '\n\ndependencies {\n'
                    '    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n'
                    '    // FileProvider for "copy file to clipboard".\n'
                    '    implementation("androidx.core:core:1.13.1")\n'
                    '}\n'
                )
            else:
                warn('Android: compileOptions not found, desugaring not enabled')
        gradle.write_text(gradle_text, encoding='utf-8')

    # Battery: Android 9+ knows the remaining charge time itself
    # (BatteryManager.computeChargeTimeRemaining). Expose it to Dart on the
    # channel "homeclip/battery" (see lib/services/battery_service.dart).
    activities = list((root / 'android/app/src/main/kotlin').rglob('MainActivity.kt'))
    if not activities:
        warn('Android: MainActivity.kt not found, exact charge time unavailable')
    for activity in activities:
        source = activity.read_text(encoding='utf-8')
        if 'homeclip/battery' in source:
            continue
        match = re.match(r'\s*package\s+([\w.]+)', source)
        if not match or 'class MainActivity : FlutterActivity()' not in source or '{' in source:
            warn(f'Android: {activity.name} differs from the Flutter template, battery channel skipped')
            continue
        package = match.group(1)
        activity.write_text(f"""package {package}

import android.Manifest
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {{
    private val pendingShares = mutableListOf<Map<String, Any?>>()
    private var shareChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // HomeClip: "Teilen -> HomeClip" (files/text from other apps).
        shareChannel = MethodChannel(messenger, "homeclip/share").also {{ channel ->
            channel.setMethodCallHandler {{ call, result ->
                if (call.method == "takePending") {{
                    val items = synchronized(pendingShares) {{
                        ArrayList(pendingShares).also {{ pendingShares.clear() }}
                    }}
                    result.success(items)
                }} else {{
                    result.notImplemented()
                }}
            }}
        }}
        handleShareIntent(intent)
        // HomeClip: put a received file/picture on the clipboard (content://
        // URI of a copy in cache/clipboard, served by HomeClip's FileProvider).
        MethodChannel(messenger, "homeclip/clipboard")
            .setMethodCallHandler {{ call, result ->
                if (call.method == "openUrl") {{
                    // 0.15+: links open in the browser.
                    val url = call.argument<String>("url")
                    if (url == null || !(url.startsWith("http://") || url.startsWith("https://"))) {{
                        result.success(false)
                        return@setMethodCallHandler
                    }}
                    try {{
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    }} catch (e: Exception) {{
                        result.success(false)
                    }}
                    return@setMethodCallHandler
                }}
                if (call.method != "copyFile") {{
                    result.notImplemented()
                    return@setMethodCallHandler
                }}
                val path = call.argument<String>("path")
                val name = call.argument<String>("name")
                val mime = call.argument<String>("mime")
                if (path == null) {{
                    result.error("clipboard", "Kein Pfad", null)
                    return@setMethodCallHandler
                }}
                Thread {{
                    try {{
                        val source = File(path)
                        val dir = File(cacheDir, "clipboard")
                        dir.deleteRecursively()
                        dir.mkdirs()
                        val safe = (name ?: source.name)
                            .substringAfterLast('/')
                            .map {{ c -> if (c < ' ' || "\\\\/:*?\\"<>|".indexOf(c) >= 0) '_' else c }}.joinToString("")
                            .ifBlank {{ "Datei" }}
                        val target = File(dir, safe)
                        source.copyTo(target, overwrite = true)
                        val uri = FileProvider.getUriForFile(this, "$packageName.homeclip.clipboard", target)
                        val type = if (mime.isNullOrBlank()) (contentResolver.getType(uri) ?: "application/octet-stream") else mime
                        runOnUiThread {{
                            try {{
                                val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                                clipboard.setPrimaryClip(ClipData(safe, arrayOf(type), ClipData.Item(uri)))
                                result.success(true)
                            }} catch (e: Exception) {{
                                result.error("clipboard", e.message, null)
                            }}
                        }}
                    }} catch (e: Exception) {{
                        runOnUiThread {{ result.error("clipboard", e.message, null) }}
                    }}
                }}.start()
            }}
        // HomeClip: exact remaining charge time (Android 9+), -1 if unknown.
        MethodChannel(messenger, "homeclip/battery")
            .setMethodCallHandler {{ call, result ->
                if (call.method == "chargeTimeRemaining") {{
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {{
                        val manager = getSystemService(Context.BATTERY_SERVICE) as BatteryManager
                        result.success(manager.computeChargeTimeRemaining())
                    }} else {{
                        result.success(-1L)
                    }}
                }} else {{
                    result.notImplemented()
                }}
            }}
        // HomeClip: keep serving new files while in the background.
        MethodChannel(messenger, "homeclip/keepalive")
            .setMethodCallHandler {{ call, result ->
                try {{
                    when (call.method) {{
                        "start", "update" -> {{
                            val count = call.argument<Int>("count") ?: 1
                            if (call.method == "start") askForNotifications()
                            val intent = Intent(this, HomeClipKeepAliveService::class.java)
                                .putExtra(HomeClipKeepAliveService.EXTRA_COUNT, count)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                                startForegroundService(intent)
                            }} else {{
                                startService(intent)
                            }}
                            result.success(null)
                        }}
                        "stop" -> {{
                            stopService(Intent(this, HomeClipKeepAliveService::class.java))
                            result.success(null)
                        }}
                        else -> result.notImplemented()
                    }}
                }} catch (e: Exception) {{
                    result.error("keepalive", e.message, null)
                }}
            }}
    }}

    override fun onNewIntent(intent: Intent) {{
        super.onNewIntent(intent)
        setIntent(intent)
        handleShareIntent(intent)
    }}

    private fun handleShareIntent(intent: Intent?) {{
        if (intent == null) return
        val action = intent.action
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return
        if (intent.getBooleanExtra("homeclip_handled", false)) return
        intent.putExtra("homeclip_handled", true)
        val uris = ArrayList<Uri>()
        if (action == Intent.ACTION_SEND) {{
            streamExtra(intent)?.let {{ uris.add(it) }}
        }} else {{
            streamListExtra(intent)?.let {{ uris.addAll(it) }}
        }}
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)
        // Copy on a worker thread: shared videos can be large.
        Thread {{
            val items = ArrayList<Map<String, Any?>>()
            val dir = File(cacheDir, "shared/" + System.currentTimeMillis())
            for (uri in uris) {{
                copyShared(uri, dir)?.let {{ items.add(it) }}
            }}
            if (uris.isEmpty() && !text.isNullOrBlank()) items.add(mapOf("text" to text))
            if (items.isEmpty()) return@Thread
            synchronized(pendingShares) {{ pendingShares.addAll(items) }}
            runOnUiThread {{ shareChannel?.invokeMethod("shared", null) }}
        }}.start()
    }}

    @Suppress("DEPRECATION")
    private fun streamExtra(intent: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {{
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        }} else {{
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }}

    @Suppress("DEPRECATION")
    private fun streamListExtra(intent: Intent): List<Uri>? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {{
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        }} else {{
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
        }}

    private fun copyShared(uri: Uri, dir: File): Map<String, Any?>? {{
        return try {{
            var name: String? = null
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {{ cursor ->
                if (cursor.moveToFirst()) name = cursor.getString(0)
            }}
            val safe = (name ?: uri.lastPathSegment ?: "Datei")
                .substringAfterLast('/')
                .map {{ c -> if (c < ' ' || "\\\\/:*?\\"<>|".indexOf(c) >= 0) '_' else c }}.joinToString("")
                .ifBlank {{ "Datei" }}
            dir.mkdirs()
            var target = File(dir, safe)
            var counter = 2
            while (target.exists()) {{
                target = File(dir, "${{counter}}_$safe")
                counter++
            }}
            val input = contentResolver.openInputStream(uri) ?: return null
            input.use {{ source -> target.outputStream().use {{ source.copyTo(it) }} }}
            mapOf("path" to target.absolutePath, "name" to safe, "mime" to contentResolver.getType(uri))
        }} catch (e: Exception) {{
            null
        }}
    }}

    private fun askForNotifications() {{
        // Android 13+: without this permission the service still runs, only
        // its notification is hidden. Asked once, while HomeClip is visible.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {{
            val prefs = getSharedPreferences("homeclip_native", Context.MODE_PRIVATE)
            if (!prefs.getBoolean("asked_notifications", false)) {{
                prefs.edit().putBoolean("asked_notifications", true).apply()
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4711)
            }}
        }}
    }}
}}
""", encoding='utf-8')
        # Own subclass: the manifest merger would otherwise merge this
        # provider with any plugin that also declares the plain FileProvider.
        (activity.parent / 'HomeClipFileProvider.kt').write_text(
            f'package {package}\n\n'
            'import androidx.core.content.FileProvider\n\n'
            '/** HomeClip: serves files copied to the clipboard (cache/clipboard). */\n'
            'class HomeClipFileProvider : FileProvider()\n',
            encoding='utf-8',
        )
        (activity.parent / 'HomeClipKeepAliveService.kt').write_text(f"""package {package}

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper

/**
 * HomeClip: foreground service that keeps the app process alive while files
 * the user just added are still waiting for another device. Dart stops it
 * as soon as they arrived; it also ends itself after 30 minutes or when the
 * app is swiped away from the recent apps.
 */
class HomeClipKeepAliveService : Service() {{
    companion object {{
        const val EXTRA_COUNT = "count"
        private const val CHANNEL_ID = "homeclip_sharing"
        private const val NOTIFICATION_ID = 45873
        private const val LIMIT_MS = 30L * 60L * 1000L
    }}

    private val handler = Handler(Looper.getMainLooper())
    private val stopper = Runnable {{ stopSelf() }}

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {{
        val count = intent?.getIntExtra(EXTRA_COUNT, 1) ?: 1
        val notification = buildNotification(count)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {{
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        }} else {{
            startForeground(NOTIFICATION_ID, notification)
        }}
        handler.removeCallbacks(stopper)
        handler.postDelayed(stopper, LIMIT_MS)
        return START_NOT_STICKY
    }}

    override fun onTaskRemoved(rootIntent: Intent?) {{
        // App swiped away: Flutter is gone, nothing left to serve.
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }}

    override fun onDestroy() {{
        handler.removeCallbacks(stopper)
        super.onDestroy()
    }}

    private fun buildNotification(count: Int): Notification {{
        val text = if (count == 1) "1 Datei wird für deine Geräte bereitgestellt"
            else "$count Dateien werden für deine Geräte bereitgestellt"
        val open = PendingIntent.getActivity(
            this, 0,
            packageManager.getLaunchIntentForPackage(packageName) ?: Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
            val manager = getSystemService(NotificationManager::class.java)
            if (manager.getNotificationChannel(CHANNEL_ID) == null) {{
                manager.createNotificationChannel(
                    NotificationChannel(CHANNEL_ID, "Dateien bereitstellen", NotificationManager.IMPORTANCE_LOW)
                )
            }}
            Notification.Builder(this, CHANNEL_ID)
        }} else {{
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }}
        return builder
            .setContentTitle("HomeClip")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_sys_upload)
            .setContentIntent(open)
            .setOngoing(true)
            .build()
    }}
}}
""", encoding='utf-8')
        manifest_text = manifest.read_text(encoding='utf-8')
        extra_permissions = [
            'android.permission.FOREGROUND_SERVICE',
            'android.permission.FOREGROUND_SERVICE_DATA_SYNC',
            'android.permission.POST_NOTIFICATIONS',
        ]
        missing = [x for x in extra_permissions if f'android:name="{x}"' not in manifest_text]
        if missing:
            end = manifest_text.find('>', manifest_text.find('<manifest'))
            manifest_text = (manifest_text[:end + 1]
                             + ''.join(f'\n    <uses-permission android:name="{x}" />' for x in missing)
                             + manifest_text[end + 1:])
        if 'android.intent.action.SEND_MULTIPLE' not in manifest_text:
            share_filters = (
                '            <!-- HomeClip: appear in the system share sheet. -->\n'
                '            <intent-filter>\n'
                '                <action android:name="android.intent.action.SEND" />\n'
                '                <category android:name="android.intent.category.DEFAULT" />\n'
                '                <data android:mimeType="*/*" />\n'
                '            </intent-filter>\n'
                '            <intent-filter>\n'
                '                <action android:name="android.intent.action.SEND_MULTIPLE" />\n'
                '                <category android:name="android.intent.category.DEFAULT" />\n'
                '                <data android:mimeType="*/*" />\n'
                '            </intent-filter>\n'
                '        </activity>'
            )
            if '        </activity>' in manifest_text:
                manifest_text = manifest_text.replace('        </activity>', share_filters, 1)
            else:
                warn('Android: </activity> not found, share target not added')
        if 'homeclip.clipboard' not in manifest_text:
            manifest_text = manifest_text.replace(
                '    </application>',
                '        <!-- HomeClip: files/pictures copied to the clipboard. -->\n'
                '        <provider\n'
                '            android:name=".HomeClipFileProvider"\n'
                '            android:authorities="${applicationId}.homeclip.clipboard"\n'
                '            android:exported="false"\n'
                '            android:grantUriPermissions="true">\n'
                '            <meta-data\n'
                '                android:name="android.support.FILE_PROVIDER_PATHS"\n'
                '                android:resource="@xml/homeclip_clipboard_paths" />\n'
                '        </provider>\n'
                '    </application>',
                1,
            )
            xml_dir = root / 'android/app/src/main/res/xml'
            xml_dir.mkdir(parents=True, exist_ok=True)
            (xml_dir / 'homeclip_clipboard_paths.xml').write_text(
                '<?xml version="1.0" encoding="utf-8"?>\n'
                '<paths>\n'
                '    <cache-path name="clipboard" path="clipboard/" />\n'
                '</paths>\n',
                encoding='utf-8',
            )
        if 'HomeClipKeepAliveService' not in manifest_text:
            manifest_text = manifest_text.replace(
                '    </application>',
                '        <service\n'
                '            android:name=".HomeClipKeepAliveService"\n'
                '            android:exported="false"\n'
                '            android:foregroundServiceType="dataSync" />\n'
                '    </application>',
                1,
            )
        manifest.write_text(manifest_text, encoding='utf-8')
        print(f'Android: battery + keep-alive channels, KeepAlive service added ({activity.name})')

    copied = overlay('android/app/src/main/res')
    print('Android: native DNS-SD permissions configured; targetSdk pinned to 36; predictive back; release signing hook')
    print(f'Android: branding applied ({copied} files: adaptive/themed icon, light/dark splash)')

# -------------------------------------------------------------------- iOS --
plist = root / 'ios/Runner/Info.plist'
if plist.exists():
    with plist.open('rb') as stream:
        settings = plistlib.load(stream)
    settings['CFBundleDisplayName'] = APP_NAME
    settings['NSLocalNetworkUsageDescription'] = (
        'HomeClip findet deine eigenen Geräte im Heimnetz und synchronisiert '
        'nur Inhalte, die du bewusst zu HomeClip hinzufügst.'
    )
    settings['NSBonjourServices'] = ['_homeclip._tcp']
    settings['NSPhotoLibraryAddUsageDescription'] = (
        'HomeClip speichert Bilder und Videos nur auf deine ausdrückliche Auswahl in Fotos.'
    )
    settings['NSPhotoLibraryUsageDescription'] = (
        'HomeClip greift nur beim gewünschten Speichern auf die Fotomediathek zu.'
    )
    settings['NSCameraUsageDescription'] = (
        'HomeClip nutzt die Kamera nur zum Scannen des Einrichtungs-QR-Codes.'
    )
    settings['UIFileSharingEnabled'] = True
    settings['LSSupportsOpeningDocumentsInPlace'] = True
    with plist.open('wb') as stream:
        plistlib.dump(settings, stream)
    print('iOS: Local Network privacy and _homeclip._tcp Bonjour service configured')

    assets = root / 'ios/Runner/Assets.xcassets'
    # Replace (not merge) the icon/launch sets so no stale Flutter PNGs remain
    # that Contents.json no longer references (actool would warn about them).
    for name in ('AppIcon.appiconset', 'LaunchImage.imageset'):
        if (assets / name).exists():
            shutil.rmtree(assets / name)
    copied = overlay('ios/Runner/Assets.xcassets')

    storyboard = root / 'ios/Runner/Base.lproj/LaunchScreen.storyboard'
    if storyboard.exists():
        sb = storyboard.read_text(encoding='utf-8')
        white = ('<color key="backgroundColor" red="1" green="1" blue="1" alpha="1" '
                 'colorSpace="custom" customColorSpace="sRGB"/>')
        if 'name="LaunchBackground"' not in sb and white in sb and '<resources>' in sb:
            sb = sb.replace(white, '<color key="backgroundColor" name="LaunchBackground"/>', 1)
            sb = sb.replace(
                '<resources>',
                '<resources>\n        <namedColor name="LaunchBackground">\n'
                '            <color red="0.953" green="0.957" blue="0.973" alpha="1" '
                'colorSpace="custom" customColorSpace="sRGB"/>\n'
                '        </namedColor>',
                1,
            )
            if 'name="Named colors"' not in sb:
                sb = sb.replace(
                    '<dependencies>',
                    '<dependencies>\n        <capability name="Named colors" minToolsVersion="9.0"/>',
                    1,
                )
            sb = re.sub(r'<image name="LaunchImage" width="\d+" height="\d+"/>',
                        '<image name="LaunchImage" width="112" height="112"/>', sb)
            storyboard.write_text(sb, encoding='utf-8')
            print('iOS: launch screen follows light/dark mode')
        elif 'name="LaunchBackground"' not in sb:
            warn('iOS launch screen layout differs from the Flutter template; background not patched')
    print(f'iOS: branding applied ({copied} files: light/dark/tinted icon, launch image)')

    # Minimum iOS 16: fc_native_video_thumbnail (video previews, 0.12+) is a
    # Swift package that requires iOS 16; Flutter's generated plugin package
    # inherits the app's deployment target, so the app must say 16 as well.
    pbxproj = root / 'ios/Runner.xcodeproj/project.pbxproj'
    if pbxproj.exists():
        text = pbxproj.read_text(encoding='utf-8')
        patched, count = re.subn(r'IPHONEOS_DEPLOYMENT_TARGET = [0-9.]+;',
                                 f'IPHONEOS_DEPLOYMENT_TARGET = {IOS_MIN};', text)
        if count:
            pbxproj.write_text(patched, encoding='utf-8')
            print(f'iOS: deployment target {IOS_MIN} ({count} build configurations)')
        else:
            warn('iOS: IPHONEOS_DEPLOYMENT_TARGET not found in project.pbxproj')
    podfile = root / 'ios/Podfile'
    if podfile.exists():
        pod = podfile.read_text(encoding='utf-8')
        pod2 = re.sub(r"^#?\s*platform :ios, '[0-9.]+'", f"platform :ios, '{IOS_MIN}'", pod, flags=re.M)
        if pod2 != pod:
            podfile.write_text(pod2, encoding='utf-8')
    info = root / 'ios/Flutter/AppFrameworkInfo.plist'
    if info.exists():
        with info.open('rb') as stream:
            framework = plistlib.load(stream)
        if 'MinimumOSVersion' in framework:
            framework['MinimumOSVersion'] = IOS_MIN
            with info.open('wb') as stream:
                plistlib.dump(framework, stream)

    # Clipboard channel "homeclip/clipboard" (lib/services/file_clipboard_service.dart):
    # a small plugin class appended to AppDelegate.swift and registered next to
    # the generated plugins - works with the classic and the UIScene template.
    delegate = root / 'ios/Runner/AppDelegate.swift'
    if delegate.exists():
        swift = delegate.read_text(encoding='utf-8')
        if 'HomeClipClipboard' not in swift:
            match = re.search(r'^([ \t]*)GeneratedPluginRegistrant\.register\(with: ([^)\n]+)\)[ \t]*$', swift, re.M)
            if match is None or 'import UIKit' not in swift:
                warn('iOS: AppDelegate.swift differs from the template, clipboard channel skipped')
            else:
                indent, registry = match.group(1), match.group(2).strip()
                registration = (
                    f'{match.group(0)}\n'
                    f'{indent}if let registrar = {registry}.registrar(forPlugin: "HomeClipClipboard") {{\n'
                    f'{indent}  HomeClipClipboard.register(with: registrar)\n'
                    f'{indent}}}'
                )
                swift = swift[:match.start()] + registration + swift[match.end():]
                swift = swift.replace('import UIKit', 'import UIKit\nimport UniformTypeIdentifiers', 1)
                swift = swift.rstrip() + '\n' + IOS_CLIPBOARD
                delegate.write_text(swift, encoding='utf-8')
                print('iOS: clipboard channel for files/pictures added')
    else:
        warn('iOS: AppDelegate.swift not found, clipboard channel skipped')

# ---------------------------------------------------------------- Windows --
runner = root / 'windows/runner'
if runner.exists():
    copied = overlay('windows/runner/resources')
    main_cpp = runner / 'main.cpp'
    patch_text(main_cpp, 'Win32Window::Size size(1280, 720);',
               'Win32Window::Size size(1040, 760);', 'Windows window size')
    patch_text(main_cpp, 'window.Create(L"homeclip", origin, size)',
               f'window.Create(L"{APP_NAME}", origin, size)', 'Windows window title')
    # Single instance: HomeClip owns TCP 45873, so a second process could
    # never start networking. Bring the running window to the front instead.
    patch_text(
        main_cpp,
        '  // Attach to console when present',
        '  // HomeClip: allow only one running instance per Windows user.\n'
        '  HANDLE single_instance = ::CreateMutexW(nullptr, TRUE, L"HomeClip.SingleInstance");\n'
        '  if (single_instance != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {\n'
        '    HWND running = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"' + APP_NAME + '");\n'
        '    if (running != nullptr) {\n'
        '      // Hidden in the notification area (tray) -> show it again.\n'
        '      if (!::IsWindowVisible(running)) ::ShowWindow(running, SW_SHOW);\n'
        '      if (::IsIconic(running)) ::ShowWindow(running, SW_RESTORE);\n'
        '      ::SetForegroundWindow(running);\n'
        '    }\n'
        '    ::CloseHandle(single_instance);\n'
        '    return EXIT_SUCCESS;\n'
        '  }\n\n'
        '  // Attach to console when present',
        'Windows single instance',
    )
    # Window/taskbar icon follows the Windows light/dark setting, like the
    # in-app logo. The .exe/Explorer icon stays the light variant (Windows
    # has no theme-dependent file icons for desktop apps).
    patch_text(runner / 'resource.h',
               '#define IDI_APP_ICON                    101\n',
               '#define IDI_APP_ICON                    101\n'
               '#define IDI_APP_ICON_DARK               102\n',
               'Windows dark icon id')
    patch_text(runner / 'Runner.rc',
               'IDI_APP_ICON            ICON                    "resources\\\\app_icon.ico"\n',
               'IDI_APP_ICON            ICON                    "resources\\\\app_icon.ico"\n'
               'IDI_APP_ICON_DARK       ICON                    "resources\\\\app_icon_dark.ico"\n',
               'Windows dark icon resource')
    win32 = runner / 'win32_window.cpp'
    patch_text(
        win32,
        '    DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,\n'
        '                          &enable_dark_mode, sizeof(enable_dark_mode));\n'
        '  }\n',
        '    DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,\n'
        '                          &enable_dark_mode, sizeof(enable_dark_mode));\n'
        '  }\n'
        '  // HomeClip: light/dark window and taskbar icon.\n'
        '  const int icon_id =\n'
        '      (result == ERROR_SUCCESS && light_mode == 0) ? IDI_APP_ICON_DARK : IDI_APP_ICON;\n'
        '  HINSTANCE icon_instance = GetModuleHandle(nullptr);\n'
        '  HICON icon_big = static_cast<HICON>(LoadImage(\n'
        '      icon_instance, MAKEINTRESOURCE(icon_id), IMAGE_ICON,\n'
        '      GetSystemMetrics(SM_CXICON), GetSystemMetrics(SM_CYICON), LR_SHARED));\n'
        '  HICON icon_small = static_cast<HICON>(LoadImage(\n'
        '      icon_instance, MAKEINTRESOURCE(icon_id), IMAGE_ICON,\n'
        '      GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON), LR_SHARED));\n'
        '  if (icon_big != nullptr) {\n'
        '    SendMessage(window, WM_SETICON, ICON_BIG, reinterpret_cast<LPARAM>(icon_big));\n'
        '  }\n'
        '  if (icon_small != nullptr) {\n'
        '    SendMessage(window, WM_SETICON, ICON_SMALL, reinterpret_cast<LPARAM>(icon_small));\n'
        '  }\n',
        'Windows themed window icon',
    )
    # Switching Windows between light and dark sends ImmersiveColorSet.
    patch_text(
        win32,
        '    case WM_DWMCOLORIZATIONCOLORCHANGED:\n',
        '    case WM_SETTINGCHANGE:\n'
        '      if (lparam != 0 &&\n'
        '          lstrcmpW(reinterpret_cast<LPCWSTR>(lparam), L"ImmersiveColorSet") == 0) {\n'
        '        UpdateTheme(hwnd);\n'
        '      }\n'
        '      break;\n'
        '    case WM_DWMCOLORIZATIONCOLORCHANGED:\n',
        'Windows theme change listener',
    )
    rc = runner / 'Runner.rc'
    for key in ('FileDescription', 'ProductName'):
        patch_text(rc, f'VALUE "{key}", "homeclip" "\\0"',
                   f'VALUE "{key}", "{APP_NAME}" "\\0"', f'Windows {key}')
    # Minimum window size so the adaptive layout never gets squeezed.
    patch_text(
        runner / 'flutter_window.cpp',
        '    case WM_FONTCHANGE:\n'
        '      flutter_controller_->engine()->ReloadSystemFonts();\n'
        '      break;\n',
        '    case WM_FONTCHANGE:\n'
        '      flutter_controller_->engine()->ReloadSystemFonts();\n'
        '      break;\n'
        '    case WM_GETMINMAXINFO: {\n'
        '      // HomeClip: keep the window large enough for the compact layout.\n'
        '      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);\n'
        '      const UINT dpi = FlutterDesktopGetDpiForHWND(hwnd);\n'
        '      info->ptMinTrackSize.x = MulDiv(380, dpi, 96);\n'
        '      info->ptMinTrackSize.y = MulDiv(560, dpi, 96);\n'
        '      return 0;\n'
        '    }\n',
        'Windows minimum size',
    )
    # Autostart with "--minimized": start hidden in the notification area.
    patch_text(runner / 'flutter_window.cpp', '#include <optional>\n',
               '#include <cwchar>\n#include <optional>\n', 'Windows cwchar include')
    patch_text(
        runner / 'flutter_window.cpp',
        '  flutter_controller_->engine()->SetNextFrameCallback([&]() {\n'
        '    this->Show();\n'
        '  });\n',
        '  flutter_controller_->engine()->SetNextFrameCallback([&]() {\n'
        '    // HomeClip: autostart passes --minimized -> stay in the tray.\n'
        '    if (wcsstr(::GetCommandLineW(), L"--minimized") == nullptr) {\n'
        '      this->Show();\n'
        '    }\n'
        '  });\n',
        'Windows start minimized to tray',
    )
    # Clipboard channel "homeclip/clipboard": the file as CF_HDROP (Explorer
    # pastes the file) plus, for pictures, CF_DIB + "PNG" prepared in Dart
    # (lib/services/file_clipboard_service.dart).
    flutter_window = runner / 'flutter_window.cpp'
    patch_text(
        flutter_window,
        '#include "flutter/generated_plugin_registrant.h"\n',
        '#include "flutter/generated_plugin_registrant.h"\n'
        + WINDOWS_CLIPBOARD_HELPERS,
        'Windows clipboard helpers',
    )
    patch_text(
        flutter_window,
        '  RegisterPlugins(flutter_controller_->engine());\n',
        '  RegisterPlugins(flutter_controller_->engine());\n'
        '  // HomeClip: copy received files/pictures to the clipboard.\n'
        '  g_homeclip_clipboard = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(\n'
        '      flutter_controller_->engine()->messenger(), "homeclip/clipboard",\n'
        '      &flutter::StandardMethodCodec::GetInstance());\n'
        '  g_homeclip_clipboard->SetMethodCallHandler(\n'
        '      [this](const flutter::MethodCall<flutter::EncodableValue>& call,\n'
        '             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {\n'
        '        const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());\n'
        '        if (call.method_name() == "readClipboard") {\n'
        '          result->Success(flutter::EncodableValue(HomeClipReadClipboard(GetHandle())));\n'
        '          return;\n'
        '        }\n'
        '        if (call.method_name() == "openUrl" && args != nullptr) {\n'
        '          const auto* url_value = HomeClipArg(*args, "url");\n'
        '          const auto* url = url_value ? std::get_if<std::string>(url_value) : nullptr;\n'
        '          result->Success(flutter::EncodableValue(url != nullptr && HomeClipOpenUrl(*url)));\n'
        '          return;\n'
        '        }\n'
        '        if (call.method_name() != "copyFile" || args == nullptr) {\n'
        '          result->NotImplemented();\n'
        '          return;\n'
        '        }\n'
        '        const std::string error = HomeClipCopyToClipboard(GetHandle(), *args);\n'
        '        if (error.empty()) {\n'
        '          result->Success(flutter::EncodableValue(true));\n'
        '        } else {\n'
        '          result->Error("clipboard", error);\n'
        '        }\n'
        '      });\n',
        'Windows clipboard channel',
    )
    patch_text(
        flutter_window,
        'void FlutterWindow::OnDestroy() {\n',
        'void FlutterWindow::OnDestroy() {\n'
        '  g_homeclip_clipboard.reset();\n',
        'Windows clipboard channel cleanup',
    )
    print(f'Windows: branding applied ({copied} files: light + dark app icon), title "{APP_NAME}", min size 380x560, single instance')

if not manifest.exists() and not plist.exists() and not runner.exists():
    print('No Android/iOS/Windows platform in this job: nothing to patch')
