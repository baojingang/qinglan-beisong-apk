from pathlib import Path

# 只修正两种“Dart 字符串内部的换行”，不要全局替换。
# 否则 dispose / 路由这种 Python 字符串拼接会被写成字面量 \n\n。
p = Path(__file__).resolve().parent / "patch_v2.py"
text = p.read_text(encoding="utf-8")

old_paste = '        _paste.text = _paste.text.trim().isEmpty ? incoming : "${_paste.text.trim()}\\n\\n$incoming";'
new_paste = (
    '        _paste.text = _paste.text.trim().isEmpty\n'
    '            ? incoming\n'
    '            : _paste.text.trim() + String.fromCharCode(10) + String.fromCharCode(10) + incoming;'
)
if old_paste in text:
    text = text.replace(old_paste, new_paste, 1)
    print("[v2-escape] paste newline fixed")
else:
    print("[v2-escape] paste pattern not found")

start_marker = '        content: const Text(\n          "方法一'
end_marker = '        actions: <Widget>['
start = text.find(start_marker)
end = text.find(end_marker, start + 1)
if start >= 0 and end > start:
    replacement = '''        content: const Text(
          "在微信/QQ 聊天里长按文件 → 用其他应用打开 → 青岚背书；也可以先保存到文件管理，再添加资料 → 从文件导入。支持 TXT、PDF、DOCX。",
          style: TextStyle(fontSize: 12.5, height: 1.7),
        ),
'''
    text = text[:start] + replacement + text[end:]
    print("[v2-escape] share help text fixed")
else:
    print("[v2-escape] share help block not found")

# deck.lastStudiedAt 是可空 DateTime，过滤“最近”时必须先判空，否则 release 编译报类型错误。
old_nullable = "return now.difference(time).inDays <= 7;"
new_nullable = "return time != null && now.difference(time).inDays <= 7;"
if old_nullable in text:
    text = text.replace(old_nullable, new_nullable, 1)
    print("[v2-escape] nullable time fixed")
else:
    print("[v2-escape] nullable time pattern not found")

p.write_text(text, encoding="utf-8")
