from pathlib import Path

# patch_v2.py 的 Dart 字符串里包含 \n\n。Python 的三引号会把它解释成真实换行，
# 导致生成的 Dart 出现 unterminated_string_literal。构建前把源码里的
# 双换行转义成 \\n\\n，写进 Dart 后仍然是合法的 "\n\n"。
p = Path(__file__).resolve().parent / "patch_v2.py"
text = p.read_text(encoding="utf-8")
count = text.count("\\n\\n")
text = text.replace("\\n\\n", "\\\\n\\\\n")
p.write_text(text, encoding="utf-8")
print(f"[v2-escape] doubled {count} newline escapes")
