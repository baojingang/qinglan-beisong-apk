from pathlib import Path

# 仅用于绕过补丁脚本里的一处引号手误：读取、修正、再执行。
source = Path(__file__).with_name("fix_import.py")
code = source.read_text(encoding="utf-8")
code = code.replace("'' import_text =", "import_text =")
exec(compile(code, str(source), "exec"))
