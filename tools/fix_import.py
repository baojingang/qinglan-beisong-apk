#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
在 GitHub Actions 构建前，对下载下来的源码做导入链路修复。

为什么不在本地改源码：
- 本机没有 Flutter/Android SDK，最终产物由 Actions 构建；
- 把补丁脚本放进公开构建仓库，任何一次构建都能复现同样的修复。

修复内容：
1. 安卓文件选择器不再用自定义扩展名过滤，改为 FileType.any；
2. 云端/微信文件 path 为 null 时，把 bytes 落到应用缓存再解析；
3. 批量导入单个文件失败不再中断整批；
4. 导入页增加可复制的错误诊断，不再只弹一个 SnackBar。
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def replace_once(text: str, old: str, new: str, label: str) -> str:
    if old not in text:
        raise SystemExit(f"[import-fix] 未找到待替换内容：{label}")
    return text.replace(old, new, 1)


# ---------------------------------------------------------------------------
# 1. 文件选择与落缓存
# ---------------------------------------------------------------------------
export_path = ROOT / "lib/core/export/export_service.dart"
export_text = export_path.read_text(encoding="utf-8")

if "package:path_provider/path_provider.dart" not in export_text:
    export_text = replace_once(
        export_text,
        'import "package:file_picker/file_picker.dart";',
        'import "package:file_picker/file_picker.dart";\n'
        'import "package:path/path.dart" as p;\n'
        'import "package:path_provider/path_provider.dart";',
        "export_service imports",
    )

start = export_text.index("  /// 选择一个文件，返回绝对路径。")
end = export_text.index("  /// 选择目录（备份到指定文件夹时使用）。")
new_pick_block = '''  /// 把一个用户主动选择的文件落到应用缓存目录，返回本地绝对路径。
  ///
  /// Android 的 SAF 经常返回 content:// 或云盘文件，PlatformFile.path 可能为
  /// null；此时用用户选择后读到的 bytes 写一份缓存。只在用户点「选择文件」
  /// 后发生，不申请「所有文件访问」权限。
  static Future<String?> _persistPickedFile(PlatformFile file) async {
    final String? pickedPath = file.path;
    if (pickedPath != null && pickedPath.isNotEmpty) {
      try {
        if (await File(pickedPath).exists()) return pickedPath;
      } on Object {
        // content:// 路径不能直接 File.exists，继续走 bytes 缓存。
      }
    }

    final Uint8List? bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) return null;

    final Directory cacheDir = await getTemporaryDirectory();
    final String original = p.basename(file.name).trim();
    final String safeName = original.isEmpty
        ? "picked_file"
        : original.replaceAll(RegExp(r'[\\/:*?"<>|]'), "_");
    final String target = p.join(
      cacheDir.path,
      "import_${DateTime.now().microsecondsSinceEpoch}_$safeName",
    );
    final File out = File(target);
    await out.writeAsBytes(bytes, flush: true);
    return target;
  }

  /// 选择一个文件，返回绝对路径。
  ///
  /// 这里刻意使用 FileType.any，不再依赖 Android 的扩展名 MIME 过滤。
  /// 部分机型/文件管理器对 .md、.docx 的 MIME 映射不完整，会导致文件在
  /// 选择器里显示为灰色甚至完全看不到。格式在本地解析器里再做校验。
  static Future<String?> pickFile({List<String>? allowedExtensions}) async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: false,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    return _persistPickedFile(result.files.first);
  }

  /// 批量选择文件。
  ///
  /// 与 pickFile 一样不做扩展名过滤；微信、QQ、网盘里的文件先进入系统
  /// 选择器，再由本地解析器判断格式。
  static Future<List<String>> pickFiles({List<String>? allowedExtensions}) async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: true,
      withData: true,
    );
    if (result == null) return const [];
    final List<String> paths = [];
    for (final PlatformFile file in result.files) {
      final String? path = await _persistPickedFile(file);
      if (path != null) paths.add(path);
    }
    return paths;
  }

'''
export_text = export_text[:start] + new_pick_block + export_text[end:]
export_path.write_text(export_text, encoding="utf-8")

# ---------------------------------------------------------------------------
# 2. 导入页：错误可见 + 单文件失败隔离 + 剪贴板入口
# ---------------------------------------------------------------------------
import_path = ROOT / "lib/features/import/import_page.dart"
import_text = import_path.read_text(encoding="utf-8")

import_text = replace_once(
    import_text,
    'import "package:beisong_app/core/export/export_service.dart";\n'
    'import "package:beisong_app/core/export/export_service.dart";',
    'import "package:beisong_app/core/export/export_service.dart";',
    "duplicate export_service import",
)

if "package:flutter/services.dart" not in import_text:
    import_text = replace_once(
        import_text,
        'import "package:flutter/material.dart";',
        'import "package:flutter/material.dart";\n'
        'import "package:flutter/services.dart";',
        "flutter services import",
    )

import_text = replace_once(
    import_text,
    '  bool _working = false;\n  String _stage = "";',
    '  bool _working = false;\n  String _stage = "";\n  String? _errorText;',
    "error field",
)

# 2.1 选择文件：不传扩展名过滤，并给出可执行的失败提示
start = import_text.index("  Future<void> _pickFiles() async {")
end = import_text.index("  void _setStage(String value) {")
new_pick_files = '''  Future<void> _pickFiles() async {
    setState(() => _errorText = null);
    try {
      final List<String> files = await ExportService.pickFiles();
      if (!mounted) return;
      if (files.isEmpty) {
        setState(() {
          _errorText = "系统文件选择器没有返回可读取的文件。\n"
              "1. 确认文件已经下载到手机本地，而不是只在微信/QQ 的聊天缓存里；\n"
              "2. 在文件选择器右上角切换到「所有文件」再试；\n"
              "3. 仍然不行时，直接复制文本到上方输入框，点「从剪贴板粘贴」后生成预览。";
        });
        return;
      }
      setState(() {
        for (final String f in files) {
          if (!_filePaths.contains(f)) _filePaths.add(f);
        }
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _errorText = "选择文件失败：$e");
      showSnack(context, "选择文件失败：$e");
    }
  }

'''
import_text = import_text[:start] + new_pick_files + import_text[end:]

# 2.2 从剪贴板粘贴（给不方便选文件的场景一个可靠入口）
start = import_text.index("  void _setStage(String value) {")
insert_at = start
paste_method = '''  Future<void> _pasteFromClipboard() async {
    final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    final String? text = data?.text;
    if (text == null || text.trim().isEmpty) {
      if (mounted) showSnack(context, "剪贴板里没有文字");
      return;
    }
    setState(() {
      _paste.text = text;
      _errorText = null;
    });
    if (mounted) showSnack(context, "已从剪贴板粘贴 ${text.length} 字");
  }

'' import_text = import_text[:insert_at] + paste_method + import_text[insert_at:]

# 2.3 生成预览：逐文件 try/catch，单个坏文件不影响整批
start = import_text.index("  Future<void> _buildPreview() async {")
end = import_text.index("  Future<void> _commit() async {")
new_build = '''  Future<void> _buildPreview() async {
    final AppSettings settings = context.read<AppState>().settings;
    if (_paste.text.trim().isEmpty && _filePaths.isEmpty) {
      showSnack(context, "请先粘贴文本或选择文件");
      return;
    }
    if (_useAi && !settings.aiEnabled) {
      showSnack(context, "远端 AI 尚未启用，请先到设置中开启并填写 Key");
      return;
    }

    setState(() {
      _working = true;
      _stage = "准备中…";
      _errorText = null;
      _drafts = [];
      _result = null;
      _docWarnings.clear();
    });

    final ImportService service = context.read<ImportService>();
    final ImportOptions options = _options(settings);
    final List<ImportBuildResult> results = [];
    final List<String> failures = [];

    try {
      if (_paste.text.trim().isNotEmpty) {
        _setStage("处理粘贴文本…");
        try {
          results.add(await service.buildFromText(
            _paste.text,
            options,
            sourceName: "粘贴文本",
          ));
        } on Object catch (e) {
          failures.add("粘贴文本：${_friendly(e)}");
        }
      }

      for (int i = 0; i < _filePaths.length; i++) {
        final String path = _filePaths[i];
        _setStage("解析文件 ${i + 1}/${_filePaths.length}：${p.basename(path)}");
        try {
          final ParsedDocument doc = await service.parseFile(path);
          _docWarnings.addAll(doc.warnings);
          results.add(await service.buildFromText(
            doc.text,
            options,
            sourceName: doc.fileName,
          ));
        } on Object catch (e) {
          // 关键：单个 PDF/DOCX 解析失败只记录，不丢弃其它已经成功的文件。
          failures.add("${p.basename(path)}：${_friendly(e)}");
        }
      }

      if (results.isEmpty) {
        final String detail = failures.isEmpty
            ? "没有可导入的文字。请检查内容，或关闭「自动清洗」后再试。"
            : failures.join("\n");
        if (mounted) setState(() => _errorText = detail);
        return;
      }

      final ImportBuildResult merged =
          results.length == 1 ? results.first : service.merge(results);
      if (!mounted) return;
      setState(() {
        _drafts = merged.drafts;
        _result = merged;
        _docWarnings.addAll(failures);
      });
      if (failures.isNotEmpty) {
        showSnack(context, "有 ${failures.length} 项未导入，详见预览上方的提示");
      }
    } on ImportException catch (e) {
      if (!mounted) return;
      setState(() => _errorText = e.message);
      showSnack(context, e.message);
    } on DocParseException catch (e) {
      if (!mounted) return;
      setState(() => _errorText = e.message);
      showSnack(context, e.message);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _errorText = "生成预览失败：${_friendly(e)}");
      showSnack(context, "生成预览失败：${_friendly(e)}");
    } finally {
      if (mounted) {
        setState(() {
          _working = false;
          _stage = "";
        });
      }
    }
  }

'''
import_text = import_text[:start] + new_build + import_text[end:]

# 2.4 错误文案转换
import_text = replace_once(
    import_text,
    "  Future<void> _commit() async {",
    '''  String _friendly(Object e) {
    if (e is ImportException) return e.message;
    if (e is DocParseException) return e.message;
    final String raw = e.toString();
    return raw.startsWith("Exception: ") ? raw.substring(11) : raw;
  }

  Future<void> _commit() async {''',
    "friendly error helper",
)

# 2.5 提交失败也进入诊断卡
import_text = replace_once(
    import_text,
    '      showSnack(context, "导入失败：$e");',
    '      setState(() => _errorText = "导入失败：${_friendly(e)}");\n'
    '      showSnack(context, "导入失败：${_friendly(e)}");',
    "commit error",
)

# 2.6 粘贴区增加剪贴板按钮
import_text = replace_once(
    import_text,
    '                      sectionHeader(context, "1. 粘贴文本"),',
    '''                      sectionHeader(
                        context,
                        "1. 粘贴文本",
                        trailing: TextButton.icon(
                          onPressed: _working ? null : _pasteFromClipboard,
                          icon: const Icon(Icons.content_paste_outlined, size: 15),
                          label: const Text("从剪贴板粘贴", style: TextStyle(fontSize: 11.5)),
                        ),
                      ),''',
    "paste header",
)

# 2.7 预览按钮下方增加可复制错误卡
import_text = replace_once(
    import_text,
    '''                      FilledButton.icon(
                        onPressed: _working ? null : _buildPreview,
                        icon: const Icon(Icons.auto_awesome_outlined, size: 16),
                        label: Text(_working ? "处理中…" : "生成导入预览"),
                      ),

                      if (_drafts.isNotEmpty) ...[''',
    '''                      FilledButton.icon(
                        onPressed: _working ? null : _buildPreview,
                        icon: const Icon(Icons.auto_awesome_outlined, size: 16),
                        label: Text(_working ? "处理中…" : "生成导入预览"),
                      ),

                      if (_errorText != null)
                        Container(
                          margin: const EdgeInsets.only(top: 10),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.danger.withOpacity(0.06),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppColors.danger.withOpacity(0.28),
                              width: 0.6,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.error_outline,
                                    size: 16,
                                    color: AppColors.danger,
                                  ),
                                  const SizedBox(width: 6),
                                  const Expanded(
                                    child: Text(
                                      "这次没有导入成功",
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.danger,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () async {
                                      await Clipboard.setData(
                                        ClipboardData(text: _errorText!),
                                      );
                                      if (mounted) {
                                        showSnack(context, "错误信息已复制");
                                      }
                                    },
                                    child: const Text(
                                      "复制",
                                      style: TextStyle(fontSize: 11),
                                    ),
                                  ),
                                ],
                              ),
                              SelectableText(
                                _errorText!,
                                style: const TextStyle(
                                  fontSize: 11,
                                  height: 1.6,
                                  color: AppColors.danger,
                                ),
                              ),
                            ],
                          ),
                        ),

                      if (_drafts.isNotEmpty) ...[''',
    "error card",
)

# 2.8 空文件提示更具体
import_text = replace_once(
    import_text,
    '"未选择文件。旧版 .doc 请先另存为 .docx；扫描版 PDF 需要 OCR 后再导入。"',
    '"未选择文件。支持 TXT / MD / DOCX / PDF（可多选）。\\n"\n'
    '                            "微信/QQ 文件请先保存到手机「文件管理」；扫描版 PDF 没有文字层，需要先 OCR。"',
    "empty file hint",
)

# 2.9 帮助面板补充入口
import_text = replace_once(
    import_text,
    '"扫描版 PDF：没有文字层，需要先 OCR；纯图片 PDF 会提示无法提取。",',
    '"扫描版 PDF：没有文字层，需要先 OCR；纯图片 PDF 会提示无法提取。\\n\\n"\n'
    '              "文件选不到/解析失败：优先用「从剪贴板粘贴」；错误卡里的文字可以一键复制发给我定位。",',
    "help text",
)

import_path.write_text(import_text, encoding="utf-8")
print("[import-fix] patched export_service.dart and import_page.dart")
