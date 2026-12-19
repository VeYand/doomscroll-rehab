import re
import sys
from pathlib import Path
from zipfile import ZipFile


TOUCH = "(Landroid/view/MotionEvent;)Z"
METHODS = {
    "dispatchTouchEvent" + TOUCH: (
        "    .registers 3\n"
        "    invoke-super {p0, p1}, Landroid/view/ViewGroup;->dispatchTouchEvent" + TOUCH + "\n"
        "    move-result v0\n"
        "    return v0\n"
    ),
    "onInterceptTouchEvent" + TOUCH: "    .registers 3\n    const/4 v0, 0x0\n    return v0\n",
    "onTouchEvent" + TOUCH: "    .registers 3\n    const/4 v0, 0x0\n    return v0\n",
    "Fvz(Landroid/view/View;[IIIIII)V": "    .registers 8\n    return-void\n",
    "onNestedScrollAccepted(Landroid/view/View;Landroid/view/View;I)V": (
        "    .registers 4\n    return-void\n"
    ),
    "onStopNestedScroll(Landroid/view/View;)V": "    .registers 2\n    return-void\n",
}


def patch_layout(path):
    source = path.read_text(encoding="utf-8")
    for signature, body in METHODS.items():
        pattern = rf"(?m)^(\.method public final {re.escape(signature)}\n)[\s\S]*?^\.end method$"
        source, count = re.subn(pattern, lambda match: match[1] + body + ".end method", source)
        if count != 1:
            raise ValueError(f"Expected one definition for {signature}, found {count}")
    path.write_text(source, encoding="utf-8")


def replace_dex(source, replacement, output):
    with ZipFile(source) as original, ZipFile(output, "w") as rebuilt:
        for entry in original.infolist():
            contents = replacement.read_bytes() if entry.filename == replacement.name else original.read(entry)
            if entry.compress_type == 0:
                # Align uncompressed native libraries for Android's 16 KiB page size.
                alignment = 16384 if entry.filename.startswith("lib/") else 4
                offset = rebuilt.fp.tell() + 30 + len(entry.filename.encode("utf-8")) + len(entry.extra)
                padding = (-(offset + 4)) % alignment
                if offset % alignment:
                    entry.extra += b"\x35\xd9" + padding.to_bytes(2, "little") + bytes(padding)
            rebuilt.writestr(entry, contents)


if __name__ == "__main__":
    operation, *paths = sys.argv[1:]
    if operation == "smali":
        patch_layout(Path(paths[0]))
    elif operation == "apk":
        replace_dex(*map(Path, paths))
    else:
        raise ValueError(f"Unknown operation: {operation}")
