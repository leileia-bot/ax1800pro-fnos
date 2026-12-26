#!/usr/bin/env python3
"""从飞牛官网下载页解析最新 ARM64 NanoPi R2S 镜像（只取其中 Debian 12 rootfs 分区）。"""
import os
import re
import sys
import urllib.request

PAGE = "https://fnnas.com/download-arm"
UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/120 Safari/537.36"

def main():
    req = urllib.request.Request(PAGE, headers={"User-Agent": UA})
    html = urllib.request.urlopen(req, timeout=40).read().decode("utf-8", "ignore")
    # 页面内嵌 JSON 形如 {"name":"友善 NanoPi R2S","url":"https://.../nanopi-r2s/...img.gz","hash":"<md5>"}
    m = re.search(r'https://[^"\\\s<>]+/nanopi-r2s/[^"\\\s<>]+\.img\.gz', html)
    url = m.group(0) if m else None
    md5 = None
    if url:
        tail = html[m.end():m.end() + 800]
        hm = re.search(r'hash\\?"\s*:\s*\\?"([0-9a-fA-F]{32})', tail)
        if hm:
            md5 = hm.group(1)
    if url and not md5:
        raise SystemExit("ERROR: 已找到 NanoPi R2S 镜像地址但未解析到 MD5")
    filename = url.rsplit("/", 1)[-1] if url else None
    if not url:
        raise SystemExit("ERROR: 无法从 fnnas.com/download-arm 解析 NanoPi R2S 镜像地址")
    vm = re.search(r"/arm/image/([0-9.]+)/nanopi-r2s/", url)
    version = vm.group(1) if vm else "unknown"
    # iso.liveupdate.fnnas.com 会对部分数据中心 IP 返回 403；官网提供的雷神下载源
    # 是同一 CDN 的源站（http://thunder.liveupdate.fnnas.com:8080/...），可正常直连。
    thunder_url = url.replace("https://iso.liveupdate.fnnas.com", "http://thunder.liveupdate.fnnas.com:8080")
    vals = {
        "FNOS_VERSION": version,
        "FNOS_IMG_URL": thunder_url,
        "FNOS_IMG_URL_ALT": url,
        "FNOS_IMG_FILENAME": filename,
        "FNOS_IMG_MD5": md5.lower(),
        "FNOS_CACHE_KEY": f"fnos-{version}-{filename}-{md5.lower()}",
    }
    for k, v in vals.items():
        print(f"{k}={v}")
        for f in (os.environ.get("GITHUB_ENV"), os.environ.get("GITHUB_OUTPUT")):
            if f:
                with open(f, "a") as fh:
                    fh.write(f"{k}={v}\n")

if __name__ == "__main__":
    main()
