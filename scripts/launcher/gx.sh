#!/bin/bash
# Check tools, build and install Generals and Zero Hour. Generals Launcher runs this
# script; it works the same from a terminal.
#
#   gx.sh doctor  mac|ios|android          list what a build needs: STATE|id|name|detail|fix
#   gx.sh fix     <id>                     install one missing item
#   gx.sh devices ios|android              list connected devices: id|name
#   gx.sh teams                            list Apple teams that can sign on this Mac: id|name
#   gx.sh build   mac|ios|android [game]   game: generals, zerohour or both (default)
#   gx.sh install ios|android <device> [game]
#   gx.sh export  ios <folder> [game]      save the built apps as .ipa files, without your game files
#   gx.sh install mac <folder> [game]       make self-contained apps with your game files inside
#   gx.sh copy    ios|android <device> <game>   copy your own game files to the device
#
# Settings, all optional unless noted:
#   GX_WORK       folder for tools and caches; about 40 GB with every target
#   GX_SOURCE     source tree to build (default: the tree this script is in)
#   GX_DEVICE     iPhone or iPad to register with Apple while building
#   GX_TEAM_ID    Apple Developer team id      (required for ios)
#   GX_BUNDLE_ID  prefix for the iOS app ids   (required for ios)
#   GX_BUNDLE_ID_GENERALS, GX_BUNDLE_ID_ZEROHOUR   full ids, to override the prefix
#   GX_ICLOUD_CONTAINER  iCloud.<id>: sync saves (iOS needs a paid developer account)
#   GX_RENEWAL=0  do not give Renewal a copy after installing; by default it gets one if it is installed   (iOS)
#   GX_MAC_APP    launcher app to take the Mac engines from
#   CNC_GENERALS_PATH, CNC_GENERALS_ZH_PATH        your game folders (for copy and mac)
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE="${GX_SOURCE:-$(cd "${HERE}/../.." && pwd)}"
WORK="${GX_WORK:-${HOME}/Generals Launcher}"
TOOLS="${WORK}/tools"
REPO_URL="${GX_REPO_URL:-https://github.com/Sausagerolls/generals-launcher.git}"

NDK_VERSION="27.2.12479018"
VULKAN_VERSION="1.4.370.0"
JOBS="${GX_JOBS:-$(( $(sysctl -n hw.logicalcpu) * 3 / 4 ))}"

BREW="$(command -v brew || ls /opt/homebrew/bin/brew 2>/dev/null || true)"
export VULKAN_SDK="${TOOLS}/VulkanSDK/macOS"
export JAVA_HOME="${JAVA_HOME:-/opt/homebrew/opt/openjdk@17}"
export PATH="${VULKAN_SDK}/bin:/opt/homebrew/bin:/opt/homebrew/opt/gradle@8/bin:${JAVA_HOME}/bin:${PATH}"
export VCPKG_DISABLE_METRICS=1
export VCPKG_DEFAULT_BINARY_CACHE="${WORK}/cache/vcpkg-archives" VCPKG_DOWNLOADS="${WORK}/cache/vcpkg-dl"
export ANDROID_HOME="${TOOLS}/android-sdk" ANDROID_NDK_HOME="${TOOLS}/android-sdk/ndk/${NDK_VERSION}"
export TMPDIR="${WORK}/cache/tmp"; mkdir -p "${TMPDIR}" 2>/dev/null || unset TMPDIR
export GRADLE_USER_HOME="${WORK}/cache/gradle" GX_ANDROID_STAGING="${TOOLS}/android-staging"
export GX_FONTS="${GX_FONTS:-${TOOLS}/ios-fonts}" GX_MOLTENVK_ROOT="${TOOLS}/MoltenVK"

die() { echo "ERROR: $*" >&2; exit 1; }
step() { echo "==> $*"; }

# One vcpkg per target if present (they can then build side by side), else a shared one.
vcpkg_root() {
    if [[ "$1" != mac && -x "${TOOLS}/vcpkg-$1/vcpkg" ]]; then echo "${TOOLS}/vcpkg-$1"; else echo "${TOOLS}/vcpkg"; fi
}

# --- doctor -----------------------------------------------------------------
report() { # id, name, detail when present, fix, then the test command
    local id="$1" name="$2" detail="$3" fix="$4"; shift 4
    if "$@" >/dev/null 2>&1; then echo "OK|${id}|${name}|${detail}|"; else echo "MISSING|${id}|${name}|Not found|${fix}"; fi
}
formula() { report "$1" "$2" "Installed" auto command -v "$3"; }
have_source() { [[ -f "${SOURCE}/CMakePresets.json" && -f "${SOURCE}/references/fbraz3-dxvk/include/spirv/include/spirv/unified1/spirv.hpp" ]]; }
have_team() { [[ -n "${GX_TEAM_ID:-}" && -n "${GX_BUNDLE_ID:-}${GX_BUNDLE_ID_ZEROHOUR:-}" ]]; }

doctor() {
    local target="$1"
    report homebrew "Homebrew" "Installed" "https://brew.sh" test -n "${BREW}"
    if [[ "${target}" == ios ]]; then
        report xcode "Xcode with the iOS SDK" "$(xcodebuild -version 2>/dev/null | head -1)" "https://apps.apple.com/app/xcode/id497799835" xcrun --sdk iphoneos --show-sdk-path
    else
        report clt "Apple command line tools" "Installed" auto xcrun --find clang
    fi
    report source "Source code" "${SOURCE}" auto have_source
    formula cmake "CMake" cmake
    formula ninja "Ninja" ninja
    formula meson "Meson" meson
    formula pkgconf "pkg-config" pkg-config
    report vulkan "Vulkan SDK" "${VULKAN_VERSION}, in the work folder" auto test -f "${VULKAN_SDK}/lib/libvulkan.dylib" -a -f "${VULKAN_SDK}/lib/libMoltenVK.dylib"
    report vcpkg "vcpkg" "In the work folder" auto test -x "$(vcpkg_root "${target}")/vcpkg"
    case "${target}" in
        ios)
            formula xcodegen "XcodeGen" xcodegen
            report moltenvk "MoltenVK for iOS" "In the work folder" auto test -d "$(moltenvk_framework)"
            report fonts "Fonts" "In the work folder" auto test -f "${GX_FONTS}/arial.ttf"
            report team "Apple team and app id" "${GX_TEAM_ID:-}" settings have_team ;;
        android)
            report openjdk@17 "Java 17" "Installed" auto test -x "${JAVA_HOME}/bin/java"
            formula gradle@8 "Gradle 8" gradle
            report android-sdk "Android SDK and NDK" "NDK ${NDK_VERSION}" auto test -f "${ANDROID_NDK_HOME}/build/cmake/android.toolchain.cmake" -a -d "${ANDROID_HOME}/platforms/android-35" ;;
    esac
}
moltenvk_framework() { echo "${TOOLS}/MoltenVK/MoltenVK/MoltenVK/dynamic/MoltenVK.xcframework/ios-arm64/MoltenVK.framework"; }

# --- fix --------------------------------------------------------------------
fix() {
    mkdir -p "${TOOLS}/dl" "${VCPKG_DEFAULT_BINARY_CACHE}" "${VCPKG_DOWNLOADS}"
    case "$1" in
        cmake|ninja|meson|pkgconf|xcodegen|openjdk@17|gradle@8)
            [[ -n "${BREW}" ]] || die "Install Homebrew first: https://brew.sh"
            "${BREW}" install "$1" ;;
        clt) xcode-select --install; echo "Finish the installer window that opened, then check again." ;;
        source)
            if [[ ! -d "${SOURCE}/.git" ]]; then
                step "Downloading the source code"
                git clone "${REPO_URL}" "${SOURCE}" || die "Could not download ${REPO_URL}"
            fi
            git -C "${SOURCE}" submodule update --init --depth 1 references/fbraz3-dxvk &&
            git -C "${SOURCE}/references/fbraz3-dxvk" submodule update --init --depth 1 ;;
        vcpkg)
            # A full clone: the version baseline needs the history.
            [[ -d "${TOOLS}/vcpkg/.git" ]] || git clone https://github.com/microsoft/vcpkg "${TOOLS}/vcpkg" || die "Download failed"
            "${TOOLS}/vcpkg/bootstrap-vcpkg.sh" -disableMetrics ;;
        vulkan)
            local zip="${TOOLS}/dl/vulkansdk-${VULKAN_VERSION}.zip" dir="${TOOLS}/dl/vulkansdk-${VULKAN_VERSION}" app
            step "Downloading the Vulkan SDK (LunarG)"
            curl -fL -C - -o "${zip}" "https://sdk.lunarg.com/sdk/download/${VULKAN_VERSION}/mac/vulkansdk-macos-${VULKAN_VERSION}.zip" || die "Download failed"
            mkdir -p "${dir}" "${TOOLS}/VulkanSDK"
            unzip -q -o "${zip}" -d "${dir}" || die "Damaged download: delete ${zip} and try again"
            app="$(ls -d "${dir}"/*.app | head -1)"
            codesign --verify --deep "${app}" || die "The Vulkan SDK installer is not correctly signed"
            "$(ls "${app}"/Contents/MacOS/* | head -1)" --root "${TOOLS}/VulkanSDK" --accept-licenses --default-answer \
                --confirm-command install com.lunarg.vulkan.ios copy_only=1 || die "The Vulkan SDK installer failed"
            [[ -f "${VULKAN_SDK}/lib/libMoltenVK.dylib" ]] || "${TOOLS}/VulkanSDK/MaintenanceTool.app/Contents/MacOS/MaintenanceTool" \
                --root "${TOOLS}/VulkanSDK" --accept-licenses --default-answer --confirm-command install com.lunarg.vulkan.moltenvk copy_only=1 ;;
        moltenvk) have_source || die "Get the source code first"; bash "${SOURCE}/scripts/build/ios/fetch-moltenvk.sh" ;;
        fonts) have_source || die "Get the source code first"; bash "${SOURCE}/scripts/build/ios/stage-fonts.sh" ;;
        android-sdk)
            [[ -x "${JAVA_HOME}/bin/java" ]] || die "Install Java 17 first"
            command -v sdkmanager >/dev/null || "${BREW}" install --cask android-commandlinetools || die "Could not install the Android tools"
            yes 2>/dev/null | sdkmanager --sdk_root="${ANDROID_HOME}" platform-tools "platforms;android-35" "build-tools;35.0.0" "ndk;${NDK_VERSION}" | tr '\r' '\n' | grep -v '^\[' ;;
        *) die "'$1' cannot be installed automatically" ;;
    esac
}

# --- build ------------------------------------------------------------------
games_for() { case "$1" in both) echo "generals zerohour" ;; generals|zerohour) echo "$1" ;; *) die "Unknown game '$1'" ;; esac; }
cmake_targets() { local g t=""; for g in $(games_for "$1"); do [[ $g == generals ]] && t+=" g_generals" || t+=" z_generals"; done; echo "$t"; }
bundle_id() {
    if [[ "$1" == generals ]]; then echo "${GX_BUNDLE_ID_GENERALS:-${GX_BUNDLE_ID}.generals}"; else echo "${GX_BUNDLE_ID_ZEROHOUR:-${GX_BUNDLE_ID}.zerohour}"; fi
}

build() {
    local target="$1" game="${2:-both}" missing root g
    games_for "${game}" >/dev/null || exit 1
    missing="$(doctor "${target}" | awk -F'|' '$1 == "MISSING" {print "  " $3}')"
    [[ -z "${missing}" ]] || die "$(printf 'Install these first:\n%s' "${missing}")"
    mkdir -p "${VCPKG_DEFAULT_BINARY_CACHE}" "${VCPKG_DOWNLOADS}"
    root="$(vcpkg_root "${target}")"
    export VCPKG_ROOT="${root}"
    cd "${SOURCE}" || exit 1
    case "${target}" in
        mac)
            step "Configuring for Mac"
            cmake --preset macos-vulkan || die "Configure failed"
            step "Building Generals and Zero Hour for Mac"   # the app always carries both
            cmake --build build/macos-vulkan --target g_generals z_generals dxvk_d3d8_install -j "${JOBS}" || die "Build failed"
            VULKAN_SDK_ROOT="${VULKAN_SDK}" bash scripts/build/macos/bundle-macos-app.sh || die "Packaging failed" ;;
        ios)
            local sdk="${TOOLS}/VulkanSDK/iOS" mvk
            mvk="$(ls -d "${sdk}"/lib/MoltenVK.xcframework/ios-arm64/* | head -1)"
            step "Configuring for iPhone and iPad"
            cmake --preset ios-vulkan -DVulkan_INCLUDE_DIR="${sdk}/include" -DVulkan_LIBRARY="${mvk}" \
                -DVulkan_MoltenVK_LIBRARY="${mvk}" -DVulkan_MoltenVK_INCLUDE_DIR="${sdk}/include" || die "Configure failed"
            step "Building for iPhone and iPad"
            # shellcheck disable=SC2046
            cmake --build build/ios-vulkan --target $(cmake_targets "${game}") dxvk_d3d8_install -j "${JOBS}" || die "Build failed"
            for g in $(games_for "${game}"); do
                step "Packaging ${g}"
                GX_GAME="${g}" GX_BUNDLE_ID="$(bundle_id "${g}")" GX_MOLTENVK="$(moltenvk_framework)" \
                    bash scripts/build/ios/package-ios-zh.sh || die "Packaging failed"
            done ;;
        android)
            # The Android build patches its own copy of DXVK, so it works in a copy of the tree.
            local tree="${WORK}/src/build-android"
            step "Preparing the Android source copy"
            mkdir -p "${tree}"
            rsync -a --exclude /build --exclude /ios/build --exclude /android/app/build --exclude /android/.gradle \
                --exclude /references/fbraz3-dxvk --exclude '/android/app/src/main/jniLibs' \
                --exclude '/android/app/src/main/java-sdl' "${SOURCE}/" "${tree}/" || die "Copy failed"
            if [[ ! -f "${tree}/references/fbraz3-dxvk/meson.build" ]]; then
                rsync -a "${SOURCE}/references/fbraz3-dxvk" "${tree}/references/" &&
                git -C "${tree}/references/fbraz3-dxvk" checkout -q -- . || die "Copy failed"
            fi
            cd "${tree}" || exit 1
            step "Building for Android"
            CMAKE_BUILD_PARALLEL_LEVEL="${JOBS}" bash scripts/build/android/build-android-zh.sh || die "Build failed"
            bash scripts/build/android/package-android-zh.sh || die "Packaging failed"
            mkdir -p "${SOURCE}/build/android-package"
            cp android/app/build/outputs/apk/debug/app-debug.apk "${SOURCE}/build/android-package/Generals-Zero-Hour-Android.apk"
            step "App ready: ${SOURCE}/build/android-package/Generals-Zero-Hour-Android.apk" ;;
        *) die "Unknown target '${target}'" ;;
    esac
    step "Build finished"
}

# --- devices ----------------------------------------------------------------
devices() {
    if [[ "$1" == ios ]]; then
        local json; json="$(mktemp)"
        xcrun devicectl list devices --json-output "${json}" >/dev/null 2>&1
        python3 -I - "${json}" <<'PY'
import json, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    h, c = d["hardwareProperties"], d["connectionProperties"]
    if h.get("platform") == "iOS" and c.get("pairingState") == "paired" and c.get("tunnelState") != "unavailable":
        print(f'{h["udid"]}|{d["deviceProperties"].get("name", "Device")} ({h.get("marketingName", h.get("deviceType", ""))})')
PY
        rm -f "${json}"
    else
        "${ANDROID_HOME}/platform-tools/adb" devices -l 2>/dev/null | awk 'NR > 1 && $2 == "device" {m = $1; for (i = 3; i <= NF; i++) if ($i ~ /^model:/) m = substr($i, 7); print $1 "|" m}'
    fi
}

teams() {
    local dir pem
    dir="$(mktemp -d)"
    security find-certificate -a -c "Apple Development" -p 2>/dev/null | awk -v d="${dir}" '/BEGIN/ {n++} {print > (d "/" n ".pem")}'
    for pem in "${dir}"/*.pem; do
        [[ -f "${pem}" ]] && openssl x509 -in "${pem}" -noout -checkend 0 >/dev/null 2>&1 &&
            openssl x509 -in "${pem}" -noout -subject -nameopt multiline,utf8 2>/dev/null |
            awk -F' = ' '/organizationalUnitName/ {ou = $2} /organizationName/ {o = $2} END {if (ou) print ou "|" o}'
    done | sort -u
    rm -rf "${dir}"
}

# Finds Apple's signing identity so macOS remembers permissions across reinstalls; "-" is ad-hoc.
mac_identity() {
    local id=""
    [[ -n "${GX_TEAM_ID:-}" ]] && id="$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development/ {print $2; exit}')"
    echo "${id:--}"
}

archive_sizes() { find "$1" -maxdepth 1 -iname "*.big" ! -name "._*" -exec stat -f "%z %N" {} + | sed "s|$1/*||" | sort; }

# The folder to copy a game's files from: the installed copy when it has the same archives, since
# copying within one disk shares the space (APFS clones); otherwise the player's own folder.
nearest_copy() {
    [[ -d "$2" && "$(archive_sizes "$2")" == "$(archive_sizes "$1")" ]] && echo "$2" || echo "$1"
}

# Kilobytes that copying from "$2" takes, nothing when it is not the player's folder "$1".
copy_size() {
    [[ "$1" == "$2" ]] || { echo 0; return; }
    du -sck "$1"/*.[bB][iI][gG] "$1/Data" 2>/dev/null | awk 'END {print $1}'
}

install_mac() {
    local folder="$1" game="$2" app g name binary template engine stage target data archive need free id base zhfrom="" inner identity
    app="${GX_MAC_APP:-}"
    if [[ -z "${app}" ]]; then
        app="$(cd "${HERE}/../.." 2>/dev/null && pwd)"                       # inside the launcher
        [[ -d "${app}/Contents/Helpers" ]] || app="${SOURCE}/build/macos-package/Generals Launcher.app"
    fi
    engine="${app}/Contents/Resources"
    [[ -d "${app}/Contents/Helpers" ]] || die "Mac engines not found in ${app}"
    [[ -d "${CNC_GENERALS_PATH:-}" ]] || die "Choose your Generals folder first"
    [[ "${game}" == generals || -d "${CNC_GENERALS_ZH_PATH:-}" ]] || die "Choose your Zero Hour folder first"
    mkdir -p "${folder}" || die "Cannot write to ${folder}"

    # Zero Hour carries the original game's files too, and Generals then shares them on disk.
    inner="${folder}/Zero Hour.app/Contents/Resources/GameData"
    base="$(nearest_copy "${CNC_GENERALS_PATH}" "${inner}/ZH_Generals")"
    [[ "${base}" != "${CNC_GENERALS_PATH}" || "${game}" == zerohour ]] ||
        base="$(nearest_copy "${CNC_GENERALS_PATH}" "${folder}/Generals.app/Contents/Resources/GameData")"
    need="$(copy_size "${CNC_GENERALS_PATH}" "${base}")"
    if [[ "${game}" != generals ]]; then
        zhfrom="$(nearest_copy "${CNC_GENERALS_ZH_PATH}" "${inner}")"
        need=$(( need + $(copy_size "${CNC_GENERALS_ZH_PATH}" "${zhfrom}") ))
    fi
    need=$(( need + 307200 ))   # engines, and room to work in
    [[ "${game}" != both ]] || need=$(( need + 307200 ))
    free="$(df -k "${folder}" | awk 'END {print $4}')"
    (( free > need )) || die "Not enough space in ${folder}: needs $(( need / 1024 )) MB, has $(( free / 1024 )) MB"

    identity="$(mac_identity)"
    for g in $([[ "${game}" == both ]] && echo "zerohour generals" || echo "${game}"); do
        if [[ $g == generals ]]; then name="Generals"; binary="GeneralsX"; archive="INI.big"; else name="Zero Hour"; binary="GeneralsXZH"; archive="INIZH.big"; fi
        template="${app}/Contents/Helpers/${name}.app"
        target="${folder}/${name}.app"
        stage="${folder}/.${name}.installing.app"
        id="$(plutil -extract CFBundleIdentifier raw "${template}/Contents/Info.plist")"
        if [[ -e "${target}" && "$(plutil -extract CFBundleIdentifier raw "${target}/Contents/Info.plist" 2>/dev/null)" != "${id}" ]]; then
            die "${target} is a different app. Move it first."
        fi
        pgrep -qf "${target}/Contents/MacOS/${binary}" && die "Quit ${name} first"

        step "Preparing ${name}"
        rm -rf "${stage}"
        STAGE="${stage}"; trap 'rm -rf "${STAGE}"' EXIT   # leave nothing behind after a failure
        ditto --norsrc "${template}" "${stage}" || die "Copy failed"
        for item in lib fontconfig dxvk.conf MoltenVK_icd.json; do
            ditto --norsrc "${engine}/${item}" "${stage}/Contents/Resources/${item}" || die "Copy failed"
        done
        data="${stage}/Contents/Resources/GameData"
        if [[ $g == generals ]]; then
            local_data "${base}" "${data}"
        else
            local_data "${zhfrom}" "${data}"
            local_data "${base}" "${data}/ZH_Generals"
            base="${target}/Contents/Resources/GameData/ZH_Generals"
        fi
        [[ -n "$(find "${data}" -maxdepth 1 -iname "${archive}")" ]] || die "${archive} is missing from your ${name} files"
        if [[ -n "${GX_ICLOUD_CONTAINER:-}" ]]; then
            plutil -replace GXCloudContainer -string "${GX_ICLOUD_CONTAINER}" "${stage}/Contents/Info.plist"
        fi

        step "Signing ${name}"
        codesign --force --sign "${identity}" "${stage}/Contents/MacOS/${binary}" &&
            codesign --force --sign "${identity}" "${stage}" || die "Signing failed"
        rm -rf "${target}"
        mv "${stage}" "${target}" || die "Could not install to ${target}"
        step "Installed: ${target}"
    done
}

# Copies the archives and the Data folder, without the metadata files other disks add.
local_data() {
    local item
    mkdir -p "$2"
    for item in "$1"/*.[bB][iI][gG] "$1/Data"; do
        [[ -e "${item}" ]] || continue
        step "Copying $(basename "${item}")"
        cp -Rc "${item}" "$2/" || die "Could not copy $(basename "${item}")"
    done
    find "$2" -name '._*' -delete
    xattr -cr "$2" 2>/dev/null   # leftover attributes would block signing
    chmod -R u+rw,go+r "$2"
}

# Renewal (github.com/Sausagerolls/renewal) keeps a copy of the app and installs it again before it expires.
renewal_add() {
    local tool="${HOME}/Library/Application Support/Renewal/renewal.py"
    [[ "${GX_RENEWAL:-1}" == 1 ]] || return 0
    [[ -x "${tool}" ]] || { [[ -z "${GX_RENEWAL:-}" ]] || echo "NOTE: Renewal is not installed, so it did not get a copy of this app."; return 0; }
    step "Giving Renewal a copy"; "${tool}" add "$1" || echo "NOTE: The app is installed, but Renewal did not get a copy. Its message is in the log."
}

# The game files too, so that Renewal can install both again if this Mac loses them. It does not take a file twice.
renewal_files() { # reads lines of: source, tab, path in the app's Documents folder
    local tool="${HOME}/Library/Application Support/Renewal/renewal.py"
    [[ "${GX_RENEWAL:-1}" == 1 && -x "${tool}" ]] || { cat >/dev/null; return 0; }
    step "Giving Renewal your game files"; "${tool}" files "$1" --list || echo "NOTE: The game files are on the device, but Renewal did not get a copy. Its message is in the log."
}

# Packs a built app as an .ipa. It is signed for the devices in its profile, and replaces a file with the same name.
save_ipa() { # app, folder, name
    local tmp part="$2/.$3.ipa.part"; [[ -d "$2" ]] || die "The folder $2 does not exist"; step "Saving $3.ipa"
    tmp="$(mktemp -d)" && mkdir "${tmp}/Payload" && ditto --norsrc --noextattr "$1" "${tmp}/Payload/$(basename "$1")" &&
        ( cd "${tmp}" && ditto -c -k --norsrc --keepParent Payload app.ipa ) && cp "${tmp}/app.ipa" "${part}" && mv -f "${part}" "$2/$3.ipa" ||
        { rm -rf "${tmp}" "${part}"; die "Could not save $3.ipa. Check that the folder can be written to and has space."; }
    rm -rf "${tmp}"; step "Saved: $2/$3.ipa"
}
export_app() {
    local g dir name; [[ "$1" == ios ]] || die "Only the iPhone and iPad apps can be saved as an .ipa"
    for g in $(games_for "${3:-both}"); do
        [[ $g == generals ]] && { dir="ios-package-generals"; name="Generals"; } || { dir="ios-package"; name="Zero Hour"; }
        [[ -d "${SOURCE}/build/${dir}/GeneralsXZH.app" ]] || die "Build ${g} for iPhone and iPad first"
        save_ipa "${SOURCE}/build/${dir}/GeneralsXZH.app" "$2" "${name}"
    done
}

install_app() {
    local target="$1" device="$2" g dir
    if [[ "${target}" == mac ]]; then
        games_for "${3:-both}" >/dev/null || exit 1
        install_mac "${device}" "${3:-both}"
        return
    fi
    if [[ "${target}" == android ]]; then
        "${ANDROID_HOME}/platform-tools/adb" -s "${device}" install -r "${SOURCE}/build/android-package/Generals-Zero-Hour-Android.apk" || die "Install failed"
        return
    fi
    for g in $(games_for "${3:-both}"); do
        [[ $g == generals ]] && dir="ios-package-generals" || dir="ios-package"
        [[ -d "${SOURCE}/build/${dir}/GeneralsXZH.app" ]] || die "Build ${g} for iPhone and iPad first"
        step "Installing ${g}"
        xcrun devicectl device install app --device "${device}" "${SOURCE}/build/${dir}/GeneralsXZH.app" || die "Install failed"
        renewal_add "${SOURCE}/build/${dir}/GeneralsXZH.app"
    done
}

# Only the game's data goes to the device: archives and the Data folder, no Windows programs.
copy_data() {
    local target="$1" device="$2" game="$3" from base item listing="" try
    if [[ "${game}" == generals ]]; then from="${CNC_GENERALS_PATH:-}"; base=""; else from="${CNC_GENERALS_ZH_PATH:-}"; base="${CNC_GENERALS_PATH:-}"; fi
    [[ -d "${from}" ]] || die "Choose your ${game} folder first"
    if [[ "${target}" == ios ]]; then
        # What is already there, as "size path", so that an interrupted copy can go on.
        listing="$(mktemp)"
        xcrun devicectl device info files --device "${device}" --domain-type appDataContainer --domain-identifier "$(bundle_id "${game}")" \
            --subdirectory Documents --json-output "${listing}" >/dev/null 2>&1
        listing="$(python3 -I -c 'import json, sys
for f in json.load(open(sys.argv[1]))["result"]["files"]: print(f["metadata"].get("size"), f["relativePath"])' "${listing}" 2>/dev/null)"
    fi
    send() { # source, path inside the app's folder
        if [[ -f "$1" ]] && grep -qxF "$(stat -f %z "$1") $2" <<< "${listing}"; then
            echo "    already there: $2"
            return
        fi
        step "Copying $(basename "$1")"
        if [[ "${target}" == ios ]]; then
            for try in 1 2 3 4; do
                xcrun devicectl device copy to --device "${device}" --source "$1" --destination "Documents/$2" \
                    --domain-type appDataContainer --domain-identifier "$(bundle_id "${game}")" >/dev/null && return
                (( try < 4 )) && { echo "Connection lost, trying again"; sleep $(( try * 3 )); }
            done
            die "Could not copy $(basename "$1"). Keep the device unlocked and connected by cable, then try again; finished files are not copied twice."
        else
            "${ANDROID_HOME}/platform-tools/adb" -s "${device}" push "$1" "/sdcard/Generals Launcher/${game}/$2" || die "Could not copy $(basename "$1")"
        fi
    }
    for item in "${from}"/*.[bB][iI][gG] "${from}/Data"; do
        [[ -e "${item}" ]] && send "${item}" "$(basename "${item}")"
    done
    if [[ -n "${base}" && -d "${base}" ]]; then
        for item in "${base}"/*.[bB][iI][gG] "${base}/Data"; do
            [[ -e "${item}" ]] && send "${item}" "ZH_Generals/$(basename "${item}")"
        done
    fi
    [[ "${target}" == android ]] && echo "On the device, choose the folder: Generals Launcher/${game}"
    step "Game files copied"
    [[ "${target}" == ios ]] || return 0
    listed() { # folder, path inside the app's folder
        find "$1"/*.[bB][iI][gG] "$1/Data" -type f ! -name '._*' ! -name .DS_Store 2>/dev/null | while IFS= read -r item; do printf '%s\t%s\n' "${item}" "$2${item#"$1"/}"; done
    }
    { listed "${from}" ""; [[ -n "${base}" && -d "${base}" ]] && listed "${base}" ZH_Generals/; true; } | renewal_files "$(bundle_id "${game}")"
}

main() {
case "${1:-}" in
    doctor)  [[ "${2:-}" =~ ^(mac|ios|android)$ ]] || die "usage: gx.sh doctor mac|ios|android"; doctor "$2" ;;
    fix)     fix "${2:?which item?}" ;;
    devices) devices "${2:?ios or android?}" ;;
    teams)   teams ;;
    build)   [[ "${2:-}" =~ ^(mac|ios|android)$ ]] || die "usage: gx.sh build mac|ios|android [game]"; build "$2" "${3:-both}" ;;
    install) install_app "${2:?ios or android?}" "${3:?device?}" "${4:-both}" ;;
    export)  export_app "${2:?ios?}" "${3:?folder?}" "${4:-both}" ;;
    copy)    copy_data "${2:?ios or android?}" "${3:?device?}" "${4:?game?}" ;;
    *) awk 'NR > 1 && !/^#/ {exit} NR > 1 {sub(/^# ?/, ""); print}' "$0"; exit 1 ;;
esac
}
main "$@"; exit
