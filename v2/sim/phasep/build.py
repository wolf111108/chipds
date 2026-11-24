"""Build the Phase P zipapp from the adjacent source files."""
import argparse
from io import BytesIO
from pathlib import Path
from tempfile import NamedTemporaryFile
from zipfile import ZipFile, ZipInfo

HERE = Path(__file__).resolve().parent
TARGET = HERE / "phasep_replay.pyz"


def build():
    buffer = BytesIO()
    with ZipFile(buffer, "w") as archive:
        for name in ("__main__.py", "bg_injection.py", "operands.py", "rtl_replay.py", "stream_replay.py"):
            # ZIP_STORED with a fixed epoch and permissions yields reproducible bytes.
            info = ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            archive.writestr(info, (HERE / name).read_bytes())
    return buffer.getvalue()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="check the committed archive")
    args = parser.parse_args()
    content = build()
    if args.check:
        if not TARGET.is_file() or TARGET.read_bytes() != content:
            parser.exit(1, "Source/package mismatch. Run v2/sim/phasep/build.py to rebuild.\n")
    else:
        with NamedTemporaryFile(dir=HERE, delete=False) as stream:
            stream.write(content)
            temporary = Path(stream.name)
        temporary.chmod(0o644)
        temporary.replace(TARGET)
    print(TARGET)
