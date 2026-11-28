import "package:beisong_app/core/export/export_service.dart";
import "package:beisong_app/core/import/share_intent_service.dart";
import "package:beisong_app/core/import/doc_parser.dart";
import "package:beisong_app/core/import/import_service.dart";
import "package:beisong_app/core/text/text_normalizer.dart";
import "package:beisong_app/core/theme/app_theme.dart";
import "package:beisong_app/data/models/app_settings.dart";
import "package:beisong_app/data/models/deck.dart";
import "package:beisong_app/data/models/enums.dart";
import "package:beisong_app/data/models/memo_card.dart";
import "package:beisong_app/data/models/tag.dart";
import "package:beisong_app/data/repositories/deck_repository.dart";
import "package:beisong_app/data/repositories/tag_repository.dart";
import "package:beisong_app/features/common/ui.dart";
import "package:beisong_app/state/app_state.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:go_router/go_router.dart";
import "package:path/path.dart" as p;
import "package:provider/provider.dart";

/// 导入页：粘贴 / 批量文件 -> 清洗 -> 拆分 -> 预览勾选 -> 落库。
///
/// 隐私边界：
/// - 文件只在用户点「选择文件」后读取；
/// - 清洗、拆分、挖空全部本地完成；
/// - 只有打开「AI 增强」并同意后，才会把文本发送到用户自己配置的接口。
class ImportPage extends StatefulWidget {
  const ImportPage({super.key, this.initialDeckId});

  final int? initialDeckId;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  final TextEditingController _paste = TextEditingController();
  final TextEditingController _tags = TextEditingController();
  final TextEditingController _newDeckName = TextEditingController();

  final List<String> _filePaths = [];
  final List<String> _docWarnings = [];
  List<Deck> _decks = [];
  List<Tag> _allTags = [];
  List<ImportDraft> _drafts = [];
  ImportBuildResult? _result;

  int? _deckId;
  bool _createDeck = false;
  bool _clean = true;
  bool _makeCloze = false;
  bool _useAi = false;
  bool _detectEssay = true;
  bool _markMust = false;
  bool _markSprint = false;
  double _ratio = 0.15;
  int _splitMode = 0;

  bool _loading = true;
  bool _working = false;
  String _stage = "";
  String? _errorText;

  @override
  void initState() {
    super.initState();
    ShareIntentService.revision.addListener(_consumeShared);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      _consumeShared();
    });
  }

  Future<void> _load() async {
    final DeckRepository deckRepo = context.read<DeckRepository>();
    final TagRepository tagRepo = context.read<TagRepository>();
    final AppSettings settings = context.read<AppState>().settings;

    final List<Deck> decks = await deckRepo.all();
    final List<Tag> tags = await tagRepo.all();
    if (!mounted) return;

    int? selected = widget.initialDeckId;
    if (selected == null || !decks.any((d) => d.id == selected)) {
      selected = decks.isEmpty ? null : decks.first.id;
    }

    setState(() {
      _decks = decks;
      _allTags = tags;
      _deckId = selected;
      _ratio = settings.defaultClozeRatio;
      _splitMode = settings.defaultSplitMode;
      _clean = settings.autoCleanText;
      _loading = false;
    });
  }

  @override
  void dispose() {
    ShareIntentService.revision.removeListener(_consumeShared);
    _paste.dispose();
    _tags.dispose();
    _newDeckName.dispose();
    super.dispose();
  }

  List<String> get _tagList => _tags.text
      .split(RegExp(r"[，,、\s]+"))
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .toSet()
      .toList();

  NormalizeOptions _normalizeOptions(AppSettings settings) {
    return NormalizeOptions(
      removeWatermarks: _clean && settings.autoRemoveWatermark,
      removePageNumbers: _clean && settings.autoCleanText,
      mergeWrappedLines: _clean && settings.autoCleanText,
      dedupeRepeatedLines: _clean && settings.autoCleanText,
      normalizeSpaces: _clean,
    );
  }

  ImportOptions _options(AppSettings settings) {
    return ImportOptions(
      splitMode: _splitMode,
      tags: _tagList,
      useAi: _useAi,
      makeCloze: _makeCloze,
      clozeRatio: _ratio,
      markMustMemorize: _markMust,
      markExamSprint: _markSprint,
      detectEssay: _detectEssay,
      normalizeOptions: _normalizeOptions(settings),
    );
  }

  void _consumeShared() {
    final SharedImportPayload payload = ShareIntentService.take();
    if (!mounted || payload.isEmpty) return;
    setState(() {
      for (final String file in payload.files) {
        if (!_filePaths.contains(file)) _filePaths.add(file);
      }
      final String incoming = payload.text?.trim() ?? "";
      if (incoming.isNotEmpty) {
        _paste.text = _paste.text.trim().isEmpty
            ? incoming
            : _paste.text.trim() + String.fromCharCode(10) + String.fromCharCode(10) + incoming;
      }
      _errorText = null;
    });
    showSnack(
      context,
      payload.files.isEmpty
          ? "已接收分享文本，点「生成导入预览」继续"
          : "已接收 ${payload.files.length} 个分享文件，点「生成导入预览」继续",
    );
  }

  Future<void> _pickFiles() async {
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

  Future<void> _pasteFromClipboard() async {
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

  void _setStage(String value) {
    if (mounted) setState(() => _stage = value);
  }

  Future<void> _buildPreview() async {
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

  String _friendly(Object e) {
    if (e is ImportException) return e.message;
    if (e is DocParseException) return e.message;
    final String raw = e.toString();
    return raw.startsWith("Exception: ") ? raw.substring(11) : raw;
  }

  Future<void> _commit() async {
    final int selected = _drafts.where((d) => d.selected).length;
    if (selected == 0) {
      showSnack(context, "请至少勾选一张卡片");
      return;
    }
    if (_createDeck && _newDeckName.text.trim().isEmpty) {
      showSnack(context, "请填写新卡组名称");
      return;
    }

    setState(() => _working = true);
    try {
      final ImportService service = context.read<ImportService>();
      final ImportCommitResult result = await service.commit(
        drafts: _drafts,
        options: _options(context.read<AppState>().settings),
        targetDeckId: _createDeck ? null : _deckId,
        newDeckName: _createDeck ? _newDeckName.text.trim() : null,
      );
      if (!mounted) return;
      setState(() {
        _drafts = [];
        _result = null;
        _paste.clear();
        _filePaths.clear();
      });
      await _showCommitResult(result);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _errorText = "导入失败：${_friendly(e)}");
      showSnack(context, "导入失败：${_friendly(e)}");
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _showCommitResult(ImportCommitResult result) async {
    final bool? openDeck = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text("导入完成"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("已写入「${result.deckName}」", style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            Text("新增 ${result.inserted} 张，跳过重复 ${result.skipped} 张。", style: const TextStyle(height: 1.6)),
            const SizedBox(height: 8),
            Text(
              "重复判断依据：正面 + 背面内容的 SHA-1 指纹。",
              style: TextStyle(fontSize: 11, color: AppColors.textSoftOf(context)),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text("留在本页")),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text("查看卡组")),
        ],
      ),
    );
    if (!mounted) return;
    if (openDeck == true) {
      context.pushReplacement("/deck/${result.deckId}");
    }
  }

  Future<void> _toggleAi(bool value) async {
    final AppState appState = context.read<AppState>();
    if (value) {
      if (!appState.settings.aiEnabled) {
        final bool openSettings = await confirmAction(
          context,
          title: "AI 增强未启用",
          message: "远端 AI 是可选能力：需要先在设置中填写 OpenAI 兼容接口与 Key。本地拆分和挖空不受影响。",
          confirmText: "去设置",
          danger: false,
        );
        if (openSettings && mounted) context.push("/settings");
        return;      }
      if (!appState.settings.aiConsent) {
        final bool agree = await confirmAction(
          context,
          title: "发送文本到第三方接口？",
          message: "开启后，本次导入的文本会发送到你配置的接口用于提取考点/关键词。材料本身仍保存在本地，不会上传到本 App 的服务器。",
          confirmText: "同意并开启",
          danger: false,
        );
        if (!agree) return;
        await appState.updateSettings((s) => s.aiConsent = true);
      }
    }
    if (mounted) setState(() => _useAi = value);
  }

  void _selectAll(bool value) {
    setState(() {
      for (final ImportDraft d in _drafts) {
        d.selected = value;
      }
    });
  }

  Future<void> _editDraft(ImportDraft draft) async {
    final TextEditingController front = TextEditingController(text: draft.front);
    final TextEditingController back = TextEditingController(text: draft.back);
    final bool? save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("编辑卡片"),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: front,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(labelText: "正面 / 题目"),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: back,
                minLines: 4,
                maxLines: 10,
                decoration: const InputDecoration(labelText: "背面 / 答案"),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text("取消")),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text("保存")),
        ],
      ),
    );
    if (save == true) {
      setState(() {
        draft.front = front.text.trim();
        draft.back = back.text.trim();
        draft.type = draft.points.length >= 2 || draft.back.length > 90 ? CardType.longAnswer : draft.type;
      });
    }
    front.dispose();
    back.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppSettings settings = context.watch<AppState>().settings;

    return Scaffold(
      appBar: AppBar(
        title: const Text("导入材料"),
        actions: [
          IconButton(
            tooltip: "导入说明",
            onPressed: _showHelp,
            icon: const Icon(Icons.help_outline),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : Column(
              children: [
                if (_working) LinearProgressIndicator(minHeight: 2, backgroundColor: AppColors.lineOf(context)),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                    children: [
                      InfoBanner(
                        text: "全部清洗、拆分、挖空默认在本地完成；只有打开「AI 增强」时才会发送文本到你自己配置的接口。也支持从微信/QQ 分享文件直接导入。",
                        icon: Icons.shield_outlined,
                        action: TextButton(
                          onPressed: () => context.push("/settings"),
                          child: const Text("设置", style: TextStyle(fontSize: 11)),
                        ),
                      ),
                      if (_working && _stage.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(_stage, style: TextStyle(fontSize: 11.5, color: AppColors.textSoftOf(context))),
                        ),

                      sectionHeader(
                        context,
                        "1. 粘贴文本",
                        trailing: TextButton.icon(
                          onPressed: _working ? null : _pasteFromClipboard,
                          icon: const Icon(Icons.content_paste_outlined, size: 15),
                          label: const Text("从剪贴板粘贴", style: TextStyle(fontSize: 11.5)),
                        ),
                      ),
                      TextField(
                        controller: _paste,
                        minLines: 6,
                        maxLines: 16,
                        style: readingStyle(context, settings, size: 13.5),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          hintText: "从 PDF / 公众号 / Word 里复制的大题答案直接粘贴到这里。\n支持「一、」「1.」「（1）」「①」「【考点】」等序号自动拆分。",
                        ),
                      ),
                      if (_paste.text.trim().isNotEmpty)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () => setState(_paste.clear),
                            child: const Text("清空文本", style: TextStyle(fontSize: 11.5)),
                          ),
                        ),

                      sectionHeader(
                        context,
                        "2. 文件导入（TXT / DOCX / PDF，可多选）",
                        trailing: TextButton.icon(
                          onPressed: _working ? null : _pickFiles,
                          icon: const Icon(Icons.folder_open_outlined, size: 15),
                          label: const Text("选择文件", style: TextStyle(fontSize: 11.5)),
                        ),
                      ),
                      if (_filePaths.isEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            border: Border.all(color: AppColors.lineOf(context), width: 0.7),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            "未选择文件。支持 TXT / MD / DOCX / PDF（可多选）。\n"
                            "微信/QQ 文件请先保存到手机「文件管理」；扫描版 PDF 没有文字层，需要先 OCR。",
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11, height: 1.5, color: AppColors.textSoftOf(context)),
                          ),
                        )
                      else
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _filePaths
                              .map((path) => InputChip(
                                    label: Text(p.basename(path), style: const TextStyle(fontSize: 10.5)),
                                    onDeleted: _working
                                        ? null
                                        : () => setState(() => _filePaths.remove(path)),
                                    deleteIcon: const Icon(Icons.close, size: 14),
                                  ))
                              .toList(),
                        ),

                      sectionHeader(context, "3. 清洗与拆分"),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: _clean,
                        onChanged: (v) => setState(() => _clean = v),
                        title: const Text("自动清洗（页码 / 水印 / 折行 / 重复行）", style: TextStyle(fontSize: 13)),
                        subtitle: Text(
                          "按设置里的清洗开关执行；关闭后按原文保留",
                          style: TextStyle(fontSize: 10.5, color: AppColors.textSoftOf(context)),
                        ),
                      ),
                      Row(
                        children: [
                          Text("拆分模式", style: TextStyle(fontSize: 12, color: AppColors.textSoftOf(context))),
                          const SizedBox(width: 10),
                          ChoiceChip(
                            label: const Text("每个考点一张"),
                            selected: _splitMode == 0,
                            onSelected: (_) => setState(() => _splitMode = 0),
                          ),
                          const SizedBox(width: 6),
                          ChoiceChip(
                            label: const Text("每个大题一张"),
                            selected: _splitMode == 1,
                            onSelected: (_) => setState(() => _splitMode = 1),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _splitMode == 0
                            ? "适合政治大题：每个「一、」「1.」下的要点单独成卡，便于碎片化记忆。"
                            : "适合整段背诵：一个标题下的全部要点合并为一张卡，背面保留分点结构。",
                        style: TextStyle(fontSize: 10.5, height: 1.5, color: AppColors.textSoftOf(context)),
                      ),

                      sectionHeader(context, "4. 卡组与标签"),
                      if (!_createDeck)
                        DropdownButtonFormField<int>(
                          value: _deckId,
                          decoration: const InputDecoration(labelText: "导入到卡组"),
                          items: _decks
                              .map((d) => DropdownMenuItem<int>(value: d.id, child: Text(d.displayName)))
                              .toList(),
                          onChanged: (v) => setState(() => _deckId = v),
                        ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: _createDeck,
                        onChanged: (v) => setState(() => _createDeck = v),
                        title: const Text("新建卡组", style: TextStyle(fontSize: 13)),
                      ),
                      if (_createDeck)
                        TextField(
                          controller: _newDeckName,
                          style: const TextStyle(fontSize: 13),
                          decoration: const InputDecoration(
                            labelText: "新卡组名称",
                            hintText: "例如：马原 · 辩证法大题",
                          ),
                        ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _tags,
                        style: const TextStyle(fontSize: 13),
                        decoration: const InputDecoration(
                          labelText: "自定义标签",
                          hintText: "逗号分隔，例如：马原，必背，2026冲刺",
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      if (_allTags.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: _allTags.take(14).map((t) {
                              final bool picked = _tagList.contains(t.name);
                              return ActionChip(
                                label: Text(t.name, style: const TextStyle(fontSize: 10.5)),
                                backgroundColor: picked ? AppColors.paleGreen : null,
                                onPressed: () {
                                  if (picked) return;
                                  final String next = _tagList.isEmpty ? t.name : "${_tags.text}，${t.name}";
                                  setState(() => _tags.text = next);
                                },
                              );
                            }).toList(),
                          ),
                        ),

                      sectionHeader(context, "5. 挖空与可选 AI"),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: _makeCloze,
                        onChanged: (v) => setState(() => _makeCloze = v),
                        title: const Text("导入时生成挖空卡", style: TextStyle(fontSize: 13)),
                        subtitle: Text(
                          "本地算法按词频与线索词抽空，不联网",
                          style: TextStyle(fontSize: 10.5, color: AppColors.textSoftOf(context)),
                        ),
                      ),
                      if (_makeCloze)
                        Row(
                          children: [
                            Text("挖空比例 ${(_ratio * 100).round()}%", style: const TextStyle(fontSize: 11.5)),
                            Expanded(
                              child: Slider(
                                value: _ratio,
                                min: 0.05,
                                max: 0.4,
                                divisions: 7,
                                label: "${(_ratio * 100).round()}%",
                                onChanged: (v) => setState(() => _ratio = v),
                              ),
                            ),
                          ],
                        ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: _detectEssay,
                        onChanged: (v) => setState(() => _detectEssay = v),
                        title: const Text("自动识别英语作文模板", style: TextStyle(fontSize: 13)),
                        subtitle: Text(
                          "英文材料会提取可替换句型，生成模板填空卡",
                          style: TextStyle(fontSize: 10.5, color: AppColors.textSoftOf(context)),
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: _useAi,
                        onChanged: _toggleAi,
                        title: Row(
                          children: [
                            const Text("AI 增强（可选）", style: TextStyle(fontSize: 13)),
                            if (!settings.aiEnabled)
                              Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: Text(
                                  "未启用",
                                  style: TextStyle(fontSize: 10.5, color: AppColors.textSoftOf(context)),
                                ),
                              ),
                          ],
                        ),
                        subtitle: Text(
                          settings.aiEnabled
                              ? "用你配置的模型提取考点、关键词、作文句型；失败自动降级本地算法"
                              : "需在设置中配置 OpenAI 兼容接口与 Key",
                          style: TextStyle(fontSize: 10.5, height: 1.5, color: AppColors.textSoftOf(context)),
                        ),
                      ),
                      if (_useAi)
                        const Padding(
                          padding: EdgeInsets.only(left: 4, top: 2),
                          child: Text(
                            "已选择发送文本到第三方接口，请勿导入涉密材料。",
                            style: TextStyle(fontSize: 10.5, color: AppColors.danger),
                          ),
                        ),
                      Row(
                        children: [
                          FilterChip(
                            label: const Text("全部标必背"),
                            selected: _markMust,
                            onSelected: (v) => setState(() => _markMust = v),
                          ),
                          const SizedBox(width: 6),
                          FilterChip(
                            label: const Text("全部标考前突击"),
                            selected: _markSprint,
                            onSelected: (v) => setState(() => _markSprint = v),
                          ),
                        ],
                      ),

                      const SizedBox(height: 18),
                      FilledButton.icon(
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

                      if (_drafts.isNotEmpty) ...[
                        sectionHeader(
                          context,
                          "6. 预览与勾选（${_drafts.where((d) => d.selected).length}/${_drafts.length}）",
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton(
                                onPressed: () => _selectAll(true),
                                child: const Text("全选", style: TextStyle(fontSize: 11)),
                              ),
                              TextButton(
                                onPressed: () => _selectAll(false),
                                child: const Text("全不选", style: TextStyle(fontSize: 11)),
                              ),
                            ],
                          ),
                        ),
                        if ((_result?.warnings.isNotEmpty ?? false) || _docWarnings.isNotEmpty)
                          Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.amber.withOpacity(0.08),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (final String w in [...(_result?.warnings ?? const <String>[]), ..._docWarnings].take(5))
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      "· $w",
                                      style: const TextStyle(fontSize: 10.5, height: 1.5, color: AppColors.amber),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ..._drafts.take(40).map(_draftTile),
                        if (_drafts.length > 40)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              "为保证流畅，仅预览前 40 张；其余 ${_drafts.length - 40} 张会一并导入。",
                              style: TextStyle(fontSize: 10.5, color: AppColors.textSoftOf(context)),
                            ),
                          ),
                        if (_result != null)
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: Text("查看清洗后的全文", style: TextStyle(fontSize: 12, color: AppColors.textSoftOf(context))),
                            children: [
                              Container(
                                constraints: const BoxConstraints(maxHeight: 240),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceOf(context),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: AppColors.lineOf(context), width: 0.6),
                                ),
                                child: SingleChildScrollView(
                                  child: SelectableText(
                                    _result!.normalizedText,
                                    style: TextStyle(fontSize: 11.5, height: 1.7, color: AppColors.textSoftOf(context)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ],
                  ),
                ),
                if (_drafts.any((d) => d.selected))
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceOf(context),
                      border: Border(top: BorderSide(color: AppColors.lineOf(context), width: 0.6)),
                    ),
                    child: SafeArea(
                      top: false,
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _working ? null : _commit,
                          child: Text("导入 ${_drafts.where((d) => d.selected).length} 张卡片"),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _draftTile(ImportDraft draft) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceOf(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.lineOf(context), width: 0.6),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(
            value: draft.selected,
            onChanged: (v) => setState(() => draft.selected = v ?? false),
            visualDensity: VisualDensity.compact,
          ),
          Expanded(
            child: InkWell(
              onTap: () => _editDraft(draft),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 10, 10, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      draft.front.trim().isEmpty ? "（无正面）" : draft.front.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textOf(context)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      draft.preview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, height: 1.5, color: AppColors.textSoftOf(context)),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          _typeLabel(draft.type),
                          style: TextStyle(fontSize: 9.5, color: AppColors.sage),
                        ),
                        const SizedBox(width: 8),
                        if (draft.points.isNotEmpty)
                          Text("${draft.points.length} 个分点", style: TextStyle(fontSize: 9.5, color: AppColors.textSoftOf(context))),
                        const Spacer(),
                        Icon(Icons.edit_outlined, size: 13, color: AppColors.textSoftOf(context)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showHelp() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("导入小贴士", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            Text(
              "政治大题：整段粘贴标准答案 -> 选「每个考点一张」 -> 开启「自动清洗」-> 生成预览后检查分点是否正确。\n\n"
              "英语作文：粘贴范文或模板 -> 保持「自动识别作文模板」开启 -> 系统会提取 \"It is widely acknowledged that ...\" 这类可替换句型。\n\n"
              "扫描版 PDF：没有文字层，需要先 OCR；纯图片 PDF 会提示无法提取。\n\n"
              "文件选不到/解析失败：优先用「从剪贴板粘贴」；错误卡里的文字可以一键复制发给我定位。",
              style: TextStyle(fontSize: 12, height: 1.7, color: AppColors.textSoftOf(context)),
            ),
          ],
        ),
      ),
    );
  }

  static String _typeLabel(CardType type) {
    switch (type) {
      case CardType.basic:
        return "问答";
      case CardType.longAnswer:
        return "大题分点";
      case CardType.essayTemplate:
        return "作文模板";
      case CardType.cloze:
        return "挖空";
    }
  }
}




