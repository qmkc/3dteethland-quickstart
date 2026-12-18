"""Download a project-local MSVC compiler + Windows SDK, without Visual Studio.

Fetches the exact same packages the Visual Studio Installer would (from
Microsoft's own download servers, listed in Microsoft's official VS channel
manifest, every package SHA-256 verified), but just unpacks them into a
folder instead of going through the VS Installer / Windows Installer
registration. Nothing is registered system-wide, nothing needs admin rights,
and deleting the destination folder removes it completely.

Why: torch C++/CUDA extensions on Windows must be compiled with MSVC (nvcc
only accepts cl.exe as host compiler, and torch's ABI is MSVC's), and MSVC's
license doesn't allow conda-forge to redistribute it -- but the VS Installer
route is fragile (installs left half-done, "another installation is running"
errors, needs admin + UAC, can be uninstalled from under us).

Usage:
    python portable_msvc.py --dest DIR [--msvc-max 14.39] [--sdk 10.0.22621]
                            [--accept-license]

On success writes DIR/env.json with the PATH / INCLUDE / LIB entries to use.
Safe to re-run: finished downloads are reused, a finished install is skipped.
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import tempfile
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path

CHANNEL_URL = "https://aka.ms/vs/17/release/channel"
MANIFEST_ITEM_ID = "Microsoft.VisualStudio.Manifests.VisualStudio"
BUILDTOOLS_ID = "Microsoft.VisualStudio.Product.BuildTools"

HOST = "x64"
TARGET = "x64"

# Windows SDK installers needed to compile/link desktop x64 C/C++ code (headers,
# import libs, the UCRT, and rc.exe/mt.exe which setuptools may call).
SDK_MSIS = [
    "Windows SDK Desktop Headers x86-x86_en-us.msi",
    "Windows SDK Desktop Libs x64-x86_en-us.msi",
    "Windows SDK Desktop Tools x64-x86_en-us.msi",
    "Windows SDK for Windows Store Apps Headers-x86_en-us.msi",
    "Windows SDK for Windows Store Apps Libs-x86_en-us.msi",
    "Windows SDK for Windows Store Apps Tools-x86_en-us.msi",
    "Universal CRT Headers Libraries and Sources-x86_en-us.msi",
]


def log(msg):
    print(msg, flush=True)


def ver_key(v):
    return tuple(int(x) for x in v.split("."))


def fetch_json(url):
    with urllib.request.urlopen(url) as r:
        return json.loads(r.read())


def file_sha256(path: Path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def download(url, dest: Path, sha256: str, label: str):
    """Download url to dest unless an identical (hash-verified) copy exists."""
    sha256 = sha256.lower()
    if dest.exists() and file_sha256(dest) == sha256:
        return
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_name(dest.name + ".part")
    log(f"  下載 {label}")
    with urllib.request.urlopen(url) as r, open(tmp, "wb") as f:
        shutil.copyfileobj(r, f, 1024 * 1024)
    got = file_sha256(tmp)
    if got != sha256:
        tmp.unlink()
        raise SystemExit(f"SHA-256 不符，檔案可能損毀或被竄改: {url}\n  預期 {sha256}\n  實際 {got}")
    os.replace(tmp, dest)


def pick_package(packages, pkg_id):
    """First package with this id, preferring language-neutral, then en-US."""
    cands = [p for p in packages if p["id"].lower() == pkg_id.lower()]
    for lang in (None, "en-US"):
        for p in cands:
            if p.get("language") == lang:
                return p
    if not cands:
        raise SystemExit(f"Microsoft 的套件清單裡找不到 {pkg_id}")
    return cands[0]


def extract_vsix(vsix: Path, dest: Path):
    """A .vsix is a zip; the payload lives under Contents/ (URL-encoded names)."""
    with zipfile.ZipFile(vsix) as z:
        for info in z.infolist():
            if not info.filename.startswith("Contents/") or info.is_dir():
                continue
            rel = urllib.parse.unquote(info.filename[len("Contents/") :])
            out = dest / rel
            out.parent.mkdir(parents=True, exist_ok=True)
            with z.open(info) as src, open(out, "wb") as dst:
                shutil.copyfileobj(src, dst)


def write_vcvars_stubs(dest: Path):
    """nvcc only treats cl.exe as a Windows host compiler if it finds a VS
    layout around it: it walks up from cl.exe looking for
    VC\\Auxiliary\\Build\\vcvarsall.bat (otherwise: "Host compiler targets
    unsupported OS"), then calls vcvars64.bat from there and captures the
    resulting environment. install.ps1 has already set that environment up,
    so these are deliberately no-ops."""
    aux = dest / "VC" / "Auxiliary" / "Build"
    aux.mkdir(parents=True, exist_ok=True)
    for name in ("vcvarsall.bat", "vcvars64.bat"):
        f = aux / name
        if not f.exists():
            f.write_text(
                "@rem Placeholder for nvcc: the portable MSVC environment is already set up by install.ps1.\r\n",
                encoding="ascii",
            )


def confirm_license(channel, accept: bool):
    url = None
    for item in channel["channelItems"]:
        if item.get("id") == BUILDTOOLS_ID:
            for res in item.get("localizedResources", []):
                if res.get("language", "").lower() == "en-us":
                    url = res.get("license")
    url = url or "https://visualstudio.microsoft.com/license-terms/"
    log("MSVC 編譯器與 Windows SDK 由 Microsoft 提供，使用前須同意 Visual Studio Build Tools 授權條款：")
    log(f"  {url}")
    if accept:
        log("（已透過 --accept-license 同意）")
        return
    ans = input("輸入 y 同意並繼續，其他任意鍵取消: ").strip().lower()
    if ans not in ("y", "yes"):
        raise SystemExit("未同意授權條款，取消安裝。")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dest", required=True)
    ap.add_argument("--msvc-max", help="newest MSVC toolset to allow, e.g. 14.39 (default: newest available)")
    ap.add_argument("--sdk", default="10.0.22621", help="Windows SDK version, e.g. 10.0.22621")
    ap.add_argument("--accept-license", action="store_true")
    args = ap.parse_args()

    dest = Path(args.dest).resolve()
    env_file = dest / "env.json"
    if env_file.exists():
        write_vcvars_stubs(dest)
        log(f"專案內的 MSVC 已存在於 {dest}，略過下載。")
        return

    dl = dest / "_downloads"
    log("讀取 Microsoft 官方 Visual Studio 套件清單...")
    channel = fetch_json(CHANNEL_URL)
    confirm_license(channel, args.accept_license)
    item = next(x for x in channel["channelItems"] if x["id"] == MANIFEST_ITEM_ID)
    # Not hash-checked: the channel's "sha256" for this manifest does NOT match
    # the served file (the VS Installer validates it by signature instead).
    # It's fetched over HTTPS from Microsoft's own domain, and every package
    # payload below IS verified against the SHA-256 this manifest lists.
    man_url = item["payloads"][0]["url"]
    host = urllib.parse.urlparse(man_url).hostname or ""
    if not (host == "microsoft.com" or host.endswith(".microsoft.com")):
        raise SystemExit(f"套件清單網址不是 Microsoft 網域，停止: {man_url}")
    packages = fetch_json(man_url)["packages"]

    # ---- pick MSVC toolset -------------------------------------------------
    toolsets = {}
    pat = re.compile(rf"^microsoft\.vc\.(\d+\.\d+)\.(\d+\.\d+)\.tools\.host{HOST}\.target{TARGET}\.base$")
    for p in packages:
        m = pat.match(p["id"].lower())
        if m:
            toolsets[m.group(1)] = f"{m.group(1)}.{m.group(2)}"  # 14.39 -> 14.39.17.9
    allowed = [v for v in toolsets if not args.msvc_max or ver_key(v) <= ver_key(args.msvc_max)]
    if not allowed:
        raise SystemExit(f"找不到 <= {args.msvc_max} 的 MSVC 版本，可用版本: {sorted(toolsets, key=ver_key)}")
    msvc_short = max(allowed, key=ver_key)
    vcid = toolsets[msvc_short]
    log(f"MSVC 版本: {msvc_short}，Windows SDK: {args.sdk}")

    msvc_pkgs = [
        f"Microsoft.VC.{vcid}.Tools.Host{HOST}.Target{TARGET}.base",
        f"Microsoft.VC.{vcid}.Tools.Host{HOST}.Target{TARGET}.Res.base",
        f"Microsoft.VC.{vcid}.CRT.Headers.base",
        f"Microsoft.VC.{vcid}.CRT.{TARGET}.Desktop.base",
        f"Microsoft.VC.{vcid}.CRT.{TARGET}.Store.base",
        "Microsoft.VisualCpp.DIA.SDK",
    ]

    dest.parent.mkdir(parents=True, exist_ok=True)
    staging = Path(tempfile.mkdtemp(prefix="msvc_", dir=dest.parent))
    try:
        log("下載 MSVC 編譯器...")
        for pkg_id in msvc_pkgs:
            p = pick_package(packages, pkg_id)
            for payload in p["payloads"]:
                fname = payload["fileName"].replace("\\", "/").split("/")[-1]
                local = dl / "msvc" / fname
                download(payload["url"], local, payload["sha256"], fname)
                extract_vsix(local, staging)

        # ---- Windows SDK ---------------------------------------------------
        sdk_major = "Win11SDK" if ver_key(args.sdk) >= ver_key("10.0.22000") else "Win10SDK"
        sdk_pkg = pick_package(packages, f"{sdk_major}_{args.sdk}")
        payload_by_name = {pl["fileName"].replace("\\", "/").split("/")[-1]: pl for pl in sdk_pkg["payloads"]}
        log("下載 Windows SDK...")
        sdk_dl = dl / f"sdk_{args.sdk}"
        msi_files = []
        for msi in SDK_MSIS:
            payload = payload_by_name.get(msi)
            if payload is None:
                raise SystemExit(f"Windows SDK {args.sdk} 裡找不到 {msi}")
            local = sdk_dl / msi
            download(payload["url"], local, payload["sha256"], msi)
            msi_files.append(local)
            # An MSI's files live in external .cab files named in its Media
            # table; the names are plain 32-hex-digit strings in the binary.
            for cab in set(re.findall(rb"([0-9a-f]{32}\.cab)", local.read_bytes())):
                cab = cab.decode()
                cab_payload = payload_by_name.get(cab)
                if cab_payload:
                    download(cab_payload["url"], sdk_dl / cab, cab_payload["sha256"], cab)

        log("解開 Windows SDK...")
        sdk_tmp = staging / "_sdk"
        for msi in msi_files:
            # Administrative install (/a) just unpacks the files to TARGETDIR:
            # nothing gets registered, no admin rights needed.
            r = subprocess.run(
                ["msiexec.exe", "/a", str(msi), "/quiet", "/qn", f"TARGETDIR={sdk_tmp}"],
                check=False,
            )
            if r.returncode != 0:
                raise SystemExit(f"解開 {msi.name} 失敗 (msiexec 代碼 {r.returncode})")
        shutil.move(str(sdk_tmp / "Windows Kits"), str(staging / "Windows Kits"))
        shutil.rmtree(sdk_tmp, ignore_errors=True)

        # ---- assemble ------------------------------------------------------
        msvc_root = staging / "VC" / "Tools" / "MSVC"
        msvc_full = max((d.name for d in msvc_root.iterdir() if d.is_dir()), key=ver_key)
        sdk_inc = staging / "Windows Kits" / "10" / "Include"
        sdk_full = max(
            (d.name for d in sdk_inc.iterdir() if d.is_dir() and d.name.startswith("10.")),
            key=ver_key,
        )

        # The SDK MSIs carry libs/tools for every architecture; only x64 is
        # used here, the rest is ~600 MB of dead weight.
        other_arch = {"arm", "arm64", "x86", "chpe"}
        kits10 = staging / "Windows Kits" / "10"
        for parent in list((kits10 / "Lib" / sdk_full).iterdir()) + [kits10 / "bin" / sdk_full]:
            if parent.is_dir():
                for d in parent.iterdir():
                    if d.is_dir() and d.name.lower() in other_arch:
                        shutil.rmtree(d)
        shutil.rmtree(kits10 / "Redist", ignore_errors=True)

        # mspdbcmf.exe / link /DEBUG:FASTLINK need msdia140.dll next to link.exe.
        dia = staging / "DIA SDK" / "bin" / "amd64" / "msdia140.dll"
        if dia.exists():
            shutil.copy2(dia, msvc_root / msvc_full / "bin" / f"Host{HOST}" / TARGET)

        if dest.exists():
            for child in dest.iterdir():
                if child.name != "_downloads":
                    if child.is_dir():
                        shutil.rmtree(child)
                    else:
                        child.unlink()
        dest.mkdir(parents=True, exist_ok=True)
        for child in staging.iterdir():
            shutil.move(str(child), str(dest / child.name))
    finally:
        shutil.rmtree(staging, ignore_errors=True)

    vc = dest / "VC" / "Tools" / "MSVC" / msvc_full
    kits = dest / "Windows Kits" / "10"
    env = {
        "msvc_version": msvc_full,
        "sdk_version": sdk_full,
        "path": [
            str(vc / "bin" / f"Host{HOST}" / TARGET),
            str(kits / "bin" / sdk_full / TARGET),
        ],
        "include": [
            str(vc / "include"),
            str(kits / "Include" / sdk_full / "ucrt"),
            str(kits / "Include" / sdk_full / "shared"),
            str(kits / "Include" / sdk_full / "um"),
            str(kits / "Include" / sdk_full / "winrt"),
            str(kits / "Include" / sdk_full / "cppwinrt"),
        ],
        "lib": [
            str(vc / "lib" / TARGET),
            str(kits / "Lib" / sdk_full / "ucrt" / TARGET),
            str(kits / "Lib" / sdk_full / "um" / TARGET),
        ],
    }
    for p in env["path"] + env["include"] + env["lib"]:
        if not Path(p).is_dir():
            raise SystemExit(f"安裝結果缺少資料夾: {p}")
    if not (vc / "bin" / f"Host{HOST}" / TARGET / "cl.exe").exists():
        raise SystemExit("安裝結果找不到 cl.exe")
    write_vcvars_stubs(dest)

    # Downloads are only needed to (re)build this folder; drop them to save space.
    shutil.rmtree(dl, ignore_errors=True)
    env_file.write_text(json.dumps(env, indent=2), encoding="utf-8")
    log(f"MSVC {msvc_full} + Windows SDK {sdk_full} 已安裝到 {dest}")


if __name__ == "__main__":
    main()
