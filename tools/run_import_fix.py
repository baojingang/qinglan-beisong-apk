from pathlib import Path
import traceback

# 读取补丁脚本，修正三引号闭合与 Dart 字符串里的换行转义，再执行。
source = Path(__file__).with_name("fix_import.py")
code = source.read_text(encoding="utf-8")
code = code.replace("\n'' import_text =", "\n'''\nimport_text =")
code = code.replace('可读取的文件。\\n"', '可读取的文件。\\\\n"')
code = code.replace('聊天缓存里；\\n"', '聊天缓存里；\\\\n"')
code = code.replace('再试；\\n"', '再试；\\\\n"')
code = code.replace('failures.join("\\n")', 'failures.join("\\\\n")')
try:
    exec(compile(code, str(source), "exec"))
except Exception:
    tb = traceback.format_exc()
    print("::error file=tools/fix_import.py::" + tb.replace("\n", "%0A"))
    raise
