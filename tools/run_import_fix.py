from pathlib import Path
import traceback

# 读取补丁脚本，修正一处引号手误后执行；失败时把完整堆栈写成 GitHub annotation。
source = Path(__file__).with_name("fix_import.py")
code = source.read_text(encoding="utf-8")
code = code.replace("'' import_text =", "import_text =")
try:
    exec(compile(code, str(source), "exec"))
except Exception:
    tb = traceback.format_exc()
    print("::error file=tools/fix_import.py::" + tb.replace("\n", "%0A"))
    raise
