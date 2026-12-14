#!/usr/bin/env bash
#
# 把两个插件注入 Coda 的未签名 IPA。
#
# 用法：
#   ./Scripts/inject.sh Coda.ipa [输出.ipa]
#
# 依赖：python3、unzip、zip；签名优先用 ldid（TrollStore / 自签），
# 没有 ldid 就退回 codesign -f -s -（ad-hoc）。
#
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IPA="${1:-}"
if [[ -z "${IPA}" || ! -f "${IPA}" ]]; then
  echo "用法: $0 <Coda.ipa> [输出.ipa]" >&2
  exit 1
fi
OUT="${2:-${ROOT}/dist/Coda-Plugins-$(date +%Y%m%d-%H%M).ipa}"

DYLIB1="${ROOT}/build/CodaAutoPlay.dylib"
DYLIB2="${ROOT}/build/CodaLiveActivity.dylib"
DYLIB3="${ROOT}/build/CodaAutoNext.dylib"
DYLIB4="${ROOT}/build/CodaArtRound.dylib"
APPEX="${ROOT}/build/CodaPluginsLiveActivity.appex"
# 可选：第三方动态封面（只锁屏 / 灵动岛，需 iOS 26 编译）
DYNAMIC_COVER="${ROOT}/build/CodaDynamicCover.dylib"

for file in "${DYLIB1}" "${DYLIB2}" "${APPEX}"; do
  if [[ ! -e "${file}" ]]; then
    echo "缺少构建产物: ${file}，先执行 make all" >&2
    exit 1
  fi
done

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

echo "==> 解包"
unzip -q "${IPA}" -d "${WORK}"
APP="$(find "${WORK}/Payload" -maxdepth 1 -name '*.app' -type d | head -n 1)"
if [[ -z "${APP}" ]]; then
  echo "IPA 里找不到 .app" >&2
  exit 1
fi
echo "    ${APP}"

BIN_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "${APP}/Info.plist")"
BIN="${APP}/${BIN_NAME}"

echo "==> 拷贝 dylib"
mkdir -p "${APP}/Frameworks"
cp "${DYLIB1}" "${APP}/Frameworks/"
cp "${DYLIB2}" "${APP}/Frameworks/"
if [[ -f "${DYLIB3}" ]]; then cp "${DYLIB3}" "${APP}/Frameworks/"; fi
if [[ -f "${DYLIB4}" ]]; then cp "${DYLIB4}" "${APP}/Frameworks/"; fi
if [[ -f "${DYNAMIC_COVER}" ]]; then
  cp "${DYNAMIC_COVER}" "${APP}/Frameworks/"
fi

echo "==> 写入 LC_LOAD_DYLIB"
python3 "${ROOT}/Scripts/add_load_command.py" "${BIN}" "@executable_path/Frameworks/CodaAutoPlay.dylib"
python3 "${ROOT}/Scripts/add_load_command.py" "${BIN}" "@executable_path/Frameworks/CodaLiveActivity.dylib"
if [[ -f "${DYLIB3}" ]]; then python3 "${ROOT}/Scripts/add_load_command.py" "${BIN}" "@executable_path/Frameworks/CodaAutoNext.dylib"; fi
if [[ -f "${DYLIB4}" ]]; then python3 "${ROOT}/Scripts/add_load_command.py" "${BIN}" "@executable_path/Frameworks/CodaArtRound.dylib"; fi
if [[ -f "${DYNAMIC_COVER}" ]]; then
  python3 "${ROOT}/Scripts/add_load_command.py" "${BIN}" "@executable_path/Frameworks/CodaDynamicCover.dylib"
fi

echo "==> 嵌入 Widget 扩展"
mkdir -p "${APP}/PlugIns"
rm -rf "${APP}/PlugIns/CodaPluginsLiveActivity.appex"
cp -R "${APPEX}" "${APP}/PlugIns/"

echo "==> 补 Info.plist"
python3 "${ROOT}/Scripts/patch_plist.py" "${APP}/Info.plist"

# 快捷指令意图（可选）：dylib + Metadata.appintents，两者必须成对出现
if [[ -f "${ROOT}/build/CodaIntents.dylib" ]]; then
  echo "==> 注入 App Intents"
  cp "${ROOT}/build/CodaIntents.dylib" "${APP}/Frameworks/"
  python3 "${ROOT}/Scripts/add_load_command.py" "${BIN}" "@executable_path/Frameworks/CodaIntents.dylib"
  rm -rf "${APP}/Metadata.appintents"
  cp -R "${ROOT}/build/Metadata.appintents" "${APP}/"
fi

sign() {
  if command -v ldid >/dev/null 2>&1; then
    ldid -S "$1"
  else
    codesign --force --sign - --timestamp=none "$1"
  fi
}

echo "==> 签名（嵌套 → 外层）"
sign "${APP}/Frameworks/CodaAutoPlay.dylib"
sign "${APP}/Frameworks/CodaLiveActivity.dylib"
if [[ -f "${APP}/Frameworks/CodaAutoNext.dylib" ]]; then sign "${APP}/Frameworks/CodaAutoNext.dylib"; fi
if [[ -f "${APP}/Frameworks/CodaArtRound.dylib" ]]; then sign "${APP}/Frameworks/CodaArtRound.dylib"; fi
if [[ -f "${APP}/Frameworks/CodaDynamicCover.dylib" ]]; then
  sign "${APP}/Frameworks/CodaDynamicCover.dylib"
fi
if [[ -f "${APP}/Frameworks/CodaIntents.dylib" ]]; then
  sign "${APP}/Frameworks/CodaIntents.dylib"
fi
if [[ -d "${APP}/PlugIns/CodaPluginsLiveActivity.appex" ]]; then
  # 扩展里的可执行文件与 bundle 都要签
  find "${APP}/PlugIns/CodaPluginsLiveActivity.appex" -type f -perm -111 -maxdepth 1 -exec sign {} \;
  sign "${APP}/PlugIns/CodaPluginsLiveActivity.appex"
fi
sign "${APP}"

echo "==> 打包"
mkdir -p "$(dirname "${OUT}")"
rm -f "${OUT}"
(cd "${WORK}" && zip -qry "${OUT}" Payload)

echo "完成: ${OUT}"
echo "TrollStore 可直接安装；AltStore / SideStore / Sideloadly 会重新签名，"
echo "若安装后插件不生效，请在重签工具里勾选「注入 / 保留嵌套扩展」。"
