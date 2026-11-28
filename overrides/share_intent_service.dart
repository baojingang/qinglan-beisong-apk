import "package:flutter/foundation.dart";
import "package:flutter/services.dart";

/// 微信 / QQ / 文件管理器分享到本 App 的内容。
class SharedImportPayload {
  const SharedImportPayload({required this.files, this.text});

  final List<String> files;
  final String? text;

  bool get isEmpty => files.isEmpty && (text == null || text!.trim().isEmpty);
}

/// 接收 Android 原生分享 Intent 的桥接层。
///
/// 原生端已经把 content:// 文件复制到 cacheDir，因此 Dart 侧拿到的是
/// 可直接交给 PdfParser / DocxParser 的绝对路径，不依赖 content URI 解析。
class ShareIntentService {
  ShareIntentService._();

  static const MethodChannel _channel = MethodChannel("qinglan/share");

  /// 每次收到新分享就自增，页面监听它即可刷新，不需要轮询。
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static final List<String> _files = <String>[];
  static String? _text;
  static bool _initialized = false;

  static bool get hasPending => _files.isNotEmpty || (_text?.trim().isNotEmpty ?? false);

  /// 在 runApp 之前调用一次。
  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == "sharedFiles") {
        _ingest(call.arguments);
      }
      return null;
    });

    try {
      final dynamic initial = await _channel.invokeMethod<dynamic>("getInitialShared");
      _ingest(initial);
      // 原生侧已转交给 Dart，清掉 Activity 里的待处理列表，避免重建时重复导入。
      await _channel.invokeMethod<void>("clearPending");
    } on MissingPluginException {
      // iOS / 桌面端没有这个通道，忽略即可。
    } on PlatformException {
      // 分享内容不可读时不阻塞启动。
    }
  }

  /// 取出并清空当前待导入内容。
  static SharedImportPayload take() {
    final SharedImportPayload payload = SharedImportPayload(
      files: List<String>.unmodifiable(List<String>.from(_files)),
      text: _text,
    );
    _files.clear();
    _text = null;
    return payload;
  }

  static void _ingest(dynamic arguments) {
    if (arguments is! Map) return;
    final dynamic rawFiles = arguments["files"];
    if (rawFiles is List) {
      for (final dynamic item in rawFiles) {
        if (item is String && item.trim().isNotEmpty && !_files.contains(item)) {
          _files.add(item);
        }
      }
    }
    final dynamic rawText = arguments["text"];
    if (rawText is String && rawText.trim().isNotEmpty) {
      _text = rawText;
    }
    if (hasPending) revision.value++;
  }
}
