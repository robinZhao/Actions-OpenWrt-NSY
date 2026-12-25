#!/bin/bash
#
# OpenWrt 补丁管理与检查工具
#
# 功能:
#   1. 下载 OpenWrt 源码（支持国内镜像）
#   2. 准备内核源码（包含 OpenWrt 自己的补丁）
#   3. 合并本地补丁并测试
#   4. 支持使用 quilt 更新补丁
#
# 用法:
#   ./scripts/check-patches.sh [命令] [系统] [内核版本]
#
# 命令:
#   check    - 检查所有补丁是否能应用（默认）
#   setup    - 只准备环境，不应用本地补丁
#   refresh  - 使用 quilt refresh 更新补丁文件
#   shell    - 进入内核源码目录调试
#   clean    - 清理工作环境
#
# 示例:
#   ./scripts/check-patches.sh check openwrt 6.12
#   ./scripts/check-patches.sh refresh immortalwrt 6.12
#

# 颜色
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'

# 辅助函数（必须在使用前定义）
msg() { echo -e "${BLUE}[INFO]${NC} $*"; }
success() { echo -e "${GREEN}[ OK ]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
error() { echo -e "${RED}[ERR ]${NC} $*"; exit 1; }

# 参数
CMD="${1:-check}"
SYSTEM="${2:-openwrt}"
INPUT_VER="${3:-6.12}"

# 自动识别输入格式：
# - "6.12"    -> 内核版本，直接用
# - "25.12.7" -> OpenWrt 版本，提取主版本号 -> "25.12" -> 对应内核 "6.12"
if [[ "$INPUT_VER" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    # OpenWrt 版本格式 (如 25.12.7)
    OW_VER_MAJOR=$(echo "$INPUT_VER" | cut -d. -f1)
    OW_VER_MINOR=$(echo "$INPUT_VER" | cut -d. -f2)
    # OpenWrt 25.12 -> kernel 6.12 (取后两位)
    KERNEL_VER="6.${OW_VER_MINOR}"
    msg "OpenWrt 版本: $INPUT_VER -> 内核版本: $KERNEL_VER"
elif [[ "$INPUT_VER" =~ ^v?[0-9]+\.[0-9]+$ ]]; then
    # 内核版本格式 (如 6.12 或 v6.12)
    KERNEL_VER=$(echo "$INPUT_VER" | sed 's/^v//')
else
    KERNEL_VER="$INPUT_VER"
fi

# 路径
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
LOCAL_PATCH_DIR="$PROJECT_DIR/userpatches/$SYSTEM/target/linux/rockchip/patches-$KERNEL_VER"
WORK_DIR="$PROJECT_DIR/.workdir"

# ========== 镜像配置（国内加速）==========
# OpenWrt 镜像
OPENWRT_MIRROR_GIT="https://mirrors.tuna.tsinghua.edu.cn/git/openwrt/openwrt.git"
OPENWRT_MIRROR_GITHUB="https://github.com/openwrt/openwrt.git"

# ImmortalWrt 镜像
IMMORTALWRT_MIRROR_GIT="https://mirrors.tuna.tsinghua.edu.cn/git/immortalwrt/immortalwrt.git"
IMMORTALWRT_MIRROR_GITHUB="https://github.com/immortalwrt/immortalwrt.git"

# 内核镜像
KERNEL_MIRROR_TSINGHUA="https://mirrors.tuna.tsinghua.edu.cn/kernel"
KERNEL_MIRROR_ALIYUN="https://mirrors.aliyun.com/kernel.org"
KERNEL_MIRROR_OFFICIAL="https://cdn.kernel.org/pub/linux/kernel"

# 根据系统选择源
case "$SYSTEM" in
    openwrt)
        OPENWRT_GIT="$OPENWRT_MIRROR_GIT"
        OPENWRT_BRANCH="openwrt-25.12"
        ;;
    immortalwrt)
        OPENWRT_GIT="$IMMORTALWRT_MIRROR_GIT"
        OPENWRT_BRANCH="openwrt-25.12"
        ;;
    *)
        echo -e "${RED}错误: 不支持的系统: $SYSTEM${NC}"
        echo "支持: openwrt, immortalwrt"
        exit 1
        ;;
esac

# 下载文件（多镜像尝试）
download_file() {
    local url="$1"
    local output="$2"
    local desc="$3"

    for mirror in "$url"; do
        msg "下载 $desc..."
        msg "  URL: $mirror"
        if curl -sfL --connect-timeout 10 --max-time 300 "$mirror" -o "$output" 2>/dev/null; then
            success "下载完成"
            return 0
        fi
        warn "下载失败，尝试下一个镜像..."
    done
    return 1
}

# 下载内核（多镜像）
download_kernel() {
    local ver="$1"
    local output="$2"
    local major="${ver%%.*}"

    local mirrors=(
        "$KERNEL_MIRROR_TSINGHUA/v${major}.x/linux-$ver.tar.xz"
        "$KERNEL_MIRROR_ALIYUN/v${major}.x/linux-$ver.tar.xz"
        "$KERNEL_MIRROR_OFFICIAL/v${major}.x/linux-$ver.tar.xz"
    )

    for mirror in "${mirrors[@]}"; do
        msg "下载内核源码..."
        msg "  URL: $mirror"
        if curl -sfL --connect-timeout 10 --max-time 600 "$mirror" -o "$output" 2>/dev/null; then
            success "下载完成"
            return 0
        fi
        warn "下载失败，尝试下一个镜像..."
    done
    return 1
}

# ========== 命令实现 ==========

# 显示帮助
show_help() {
    cat << EOF
OpenWrt 补丁管理与检查工具

用法: $0 [命令] [系统] [内核版本]

命令:
  check     检查所有补丁是否能应用（默认）
  setup     准备环境（下载源码，应用 OpenWrt 补丁）
  refresh   使用 quilt refresh 更新补丁文件
  shell     进入内核源码目录（用于手动调试）
  clean     清理工作环境

系统:
  openwrt       OpenWrt 官方源
  immortalwrt   ImmortalWrt 源

内核版本:
  6.12      内核 6.12.x

镜像:
  - OpenWrt: 清华镜像 -> GitHub
  - 内核: 清华镜像 -> 阿里云 -> 官方

示例:
  $0 check openwrt 6.12
  $0 setup immortalwrt 6.12
  $0 refresh openwrt 6.12
  $0 shell openwrt 6.12
  $0 clean

EOF
}

# 清理
do_clean() {
    msg "清理工作目录..."

    # 清理 OpenWrt（保留 dl 目录中的下载缓存）
    if [ -d "$WORK_DIR/openwrt/.git" ]; then
        msg "重置 OpenWrt..."
        cd "$WORK_DIR/openwrt"

        # 备份 dl 目录
        if [ -d "dl" ]; then
            mv dl /tmp/.openwrt-dl-backup-$$
        fi

        git clean -fdx > /dev/null 2>&1
        git reset --hard HEAD > /dev/null 2>&1

        # 恢复 dl 目录
        if [ -d "/tmp/.openwrt-dl-backup-$$" ]; then
            mv /tmp/.openwrt-dl-backup-$$ dl
        fi
    fi

    # 删除解压的内核（保留 dl 中的 tarball）
    if [ -d "$WORK_DIR/openwrt/build_dir" ]; then
        msg "删除解压的内核..."
        rm -rf "$WORK_DIR/openwrt/build_dir"
    fi

    # 删除状态文件
    rm -f "$WORK_DIR/.linux_dir" "$WORK_DIR/.openwrt_dir" "$WORK_DIR/.kernel_backup"

    success "清理完成"
    msg "保留了: OpenWrt 源码 + 下载缓存 (dl/)"
    msg "完全删除: rm -rf $WORK_DIR"
}

# 准备环境
do_setup() {
    echo ""
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE}  准备补丁检查环境${NC}"
    echo -e "${BLUE}========================================${NC}"
    echo ""
    msg "系统: $SYSTEM"
    msg "分支: $OPENWRT_BRANCH"
    msg "内核: $KERNEL_VER"
    msg "本地补丁: $LOCAL_PATCH_DIR"
    echo ""

    # 检查本地补丁目录
    [ ! -d "$LOCAL_PATCH_DIR" ] && error "本地补丁目录不存在: $LOCAL_PATCH_DIR"

    local patch_count=$(find "$LOCAL_PATCH_DIR" -name "*.patch" | wc -l)
    msg "找到 $patch_count 个本地补丁"
    echo ""

    # 创建工作目录
    mkdir -p "$WORK_DIR"
    cd "$WORK_DIR"

    # 1. 克隆/重置 OpenWrt 源
    if [ ! -d "openwrt/.git" ]; then
        msg "[1/5] 克隆 OpenWrt 源码..."
        msg "  镜像: $OPENWRT_GIT"
        if ! git clone --depth=1 --branch="$OPENWRT_BRANCH" "$OPENWRT_GIT" openwrt 2>/dev/null; then
            warn "清华镜像失败，尝试 GitHub..."
            case "$SYSTEM" in
                openwrt) git clone --depth=1 --branch="$OPENWRT_BRANCH" "$OPENWRT_MIRROR_GITHUB" openwrt ;;
                immortalwrt) git clone --depth=1 --branch="$OPENWRT_BRANCH" "$IMMORTALWRT_MIRROR_GITHUB" openwrt ;;
            esac || error "克隆 OpenWrt 失败"
        fi
    else
        msg "[1/5] OpenWrt 源码已存在，重置到干净状态..."
        cd openwrt
        # 先备份 dl 目录（下载的 tarball）
        if [ -d "dl" ]; then
            mv dl /tmp/.openwrt-dl-backup-$$
        fi
        git clean -fdx > /dev/null 2>&1
        git reset --hard HEAD > /dev/null 2>&1
        # 恢复 dl 目录
        if [ -d "/tmp/.openwrt-dl-backup-$$" ]; then
            mv /tmp/.openwrt-dl-backup-$$ dl
        fi
        success "OpenWrt 已重置"
    fi
    cd openwrt 2>/dev/null || true
    echo ""

    # 2. 从 OpenWrt 获取内核信息
    msg "[2/5] 从 OpenWrt 获取内核信息..."
    local kernel_file="target/linux/generic/kernel-$KERNEL_VER"
    if [ ! -f "$kernel_file" ]; then
        error "找不到内核版本文件: $kernel_file"
    fi

    # 读取版本后缀
    KERNEL_SUFFIX=$(grep "LINUX_VERSION-$KERNEL_VER" "$kernel_file" | head -1 | sed 's/.*= *\(.*\)/\1/' | tr -d ' ')
    FULL_KERNEL_VER="${KERNEL_VER}${KERNEL_SUFFIX}"
    success "内核版本: $FULL_KERNEL_VER"

    # 检查是否有 git commit（OpenWrt 可能用 git 而不是 tarball）
    KERNEL_GIT_COMMIT=$(grep "LINUX_KERNEL_HASH\|PKG_SOURCE_VERSION\|PKG_VERSION" "$kernel_file" 2>/dev/null | grep -v "^#" | head -1)
    if [ -n "$KERNEL_GIT_COMMIT" ]; then
        msg "内核来源: $KERNEL_GIT_COMMIT"
    fi
    echo ""

    # 3. 预下载内核（使用国内镜像）
    msg "[3/5] 预下载内核源码（国内镜像）..."

    # 初始化配置
    echo "CONFIG_TARGET_rockchip=y" > .config
    echo "CONFIG_TARGET_rockchip_armv8=y" >> .config
    make defconfig > /dev/null 2>&1 || true

    # 创建 dl 目录
    mkdir -p dl

    # 检查是否已有缓存
    KERNEL_TARBALL="dl/linux-$FULL_KERNEL_VER.tar.xz"
    if [ ! -f "$KERNEL_TARBALL" ]; then
        # 尝试从国内镜像下载
        KERNEL_MAJOR="${KERNEL_VER%%.*}"
        local mirrors=(
            "https://mirrors.tuna.tsinghua.edu.cn/kernel/v${KERNEL_MAJOR}.x/linux-$FULL_KERNEL_VER.tar.xz"
            "https://mirrors.aliyun.com/kernel.org/v${KERNEL_MAJOR}.x/linux-$FULL_KERNEL_VER.tar.xz"
            "https://mirrors.ustc.edu.cn/kernel.org/v${KERNEL_MAJOR}.x/linux-$FULL_KERNEL_VER.tar.xz"
            "https://cdn.kernel.org/pub/linux/kernel/v${KERNEL_MAJOR}.x/linux-$FULL_KERNEL_VER.tar.xz"
        )

        for mirror in "${mirrors[@]}"; do
            msg "尝试下载: $mirror"
            if curl -sfL --connect-timeout 10 --max-time 600 "$mirror" -o "$KERNEL_TARBALL" 2>/dev/null; then
                success "下载完成"
                break
            fi
            warn "下载失败，尝试下一个..."
        done

        if [ ! -f "$KERNEL_TARBALL" ]; then
            error "下载内核源码失败"
        fi
    else
        msg "使用缓存: $KERNEL_TARBALL"
    fi
    echo ""

    # 4. 解压内核（确保干净状态）
    msg "[4/5] 准备内核源码..."
    LINUX_DIR="$WORK_DIR/openwrt/build_dir/linux-$KERNEL_VER/linux-$FULL_KERNEL_VER"

    # 如果内核目录已存在，先删除（确保每次都是干净状态）
    if [ -d "$LINUX_DIR" ]; then
        msg "重置内核到干净状态..."
        rm -rf "$LINUX_DIR"
    fi

    mkdir -p "$(dirname "$LINUX_DIR")"
    msg "解压: $KERNEL_TARBALL"
    tar -xf "$KERNEL_TARBALL" -C "$(dirname "$LINUX_DIR")/"

    # 如果解压后的目录名和目标不同，重命名
    if [ ! -d "$LINUX_DIR" ]; then
        # 查找解压后的实际目录
        local actual_dir=$(ls -d "$(dirname "$LINUX_DIR")"/linux-[0-9]* 2>/dev/null | head -1)
        if [ -n "$actual_dir" ]; then
            msg "重命名: $(basename "$actual_dir") -> $(basename "$LINUX_DIR")"
            mv "$actual_dir" "$LINUX_DIR"
        fi
    fi

    [ ! -d "$LINUX_DIR" ] && error "解压失败: $LINUX_DIR"
    success "内核源码: $LINUX_DIR"
    echo ""


    # 5. 应用 OpenWrt 自带补丁（按照 OpenWrt 的方式）
    msg "[5/5] 应用 OpenWrt 自带补丁..."
    cd "$LINUX_DIR"

    # OpenWrt 补丁顺序（与 Kernel/Patch/Default 一致）
    # 1. generic-backport/
    # 2. generic/ (pending)
    # 3. generic-hack/
    # 4. platform/ (rockchip patches)
    OPENWRT_BASE="$WORK_DIR/openwrt"
    GENERIC_BASE="$OPENWRT_BASE/target/linux/generic"
    PLATFORM_BASE="$OPENWRT_BASE/target/linux/rockchip"

    # 补丁目录列表（按 OpenWrt 顺序）
    PATCH_DIRS=(
        "$GENERIC_BASE/backport-$KERNEL_VER:generic-backport"
        "$GENERIC_BASE/pending-$KERNEL_VER:generic"
        "$GENERIC_BASE/hack-$KERNEL_VER:generic-hack"
        "$PLATFORM_BASE/patches-$KERNEL_VER:platform"
    )

    local total_patches=0
    local failed_patches=0

    for entry in "${PATCH_DIRS[@]}"; do
        local patch_dir="${entry%%:*}"
        local label="${entry##*:}"

        if [ ! -d "$patch_dir" ]; then
            continue
        fi

        local patch_count=$(ls "$patch_dir"/*.patch 2>/dev/null | wc -l)
        if [ "$patch_count" -eq 0 ]; then
            continue
        fi

        msg "应用 $label 补丁 ($patch_count 个)..."

        # 检查是否有 series 文件
        if [ -f "$patch_dir/series" ]; then
            # 按 series 文件顺序
            while IFS= read -r line; do
                # 跳过注释和空行
                [[ "$line" =~ ^#.*$ ]] && continue
                [[ -z "$line" ]] && continue
                local patch_file="$patch_dir/$line"
                [ -f "$patch_file" ] || continue

                local name="$line"
                ((total_patches++))
                # OpenWrt 使用: patch -f -p1
                if patch -f -p1 < "$patch_file" > /dev/null 2>&1; then
                    echo -e "  ${GREEN}✓${NC} [$label] $name"
                else
                    echo -e "  ${RED}✗${NC} [$label] $name"
                    ((failed_patches++))
                fi
            done < "$patch_dir/series"
        else
            # 按文件名排序（OpenWrt 默认行为）
            for patch_file in $(ls "$patch_dir"/*.patch 2>/dev/null | sort); do
                [ -f "$patch_file" ] || continue
                local name=$(basename "$patch_file")
                ((total_patches++))
                # OpenWrt 使用: patch -f -p1
                if patch -f -p1 < "$patch_file" > /dev/null 2>&1; then
                    echo -e "  ${GREEN}✓${NC} [$label] $name"
                else
                    echo -e "  ${RED}✗${NC} [$label] $name"
                    ((failed_patches++))
                fi
            done
        fi
    done

    echo ""
    msg "OpenWrt 补丁: 共 $total_patches 个, 失败 $failed_patches 个"
    [ $failed_patches -gt 0 ] && warn "有 OpenWrt 补丁失败！"
    echo ""

    # 保存路径（LINUX_DIR 保存为相对路径，相对于 OPENWRT_DIR）
    local linux_dir_rel="build_dir/linux-$KERNEL_VER/linux-$FULL_KERNEL_VER"
    echo "$linux_dir_rel" > "$WORK_DIR/.linux_dir"
    echo "$WORK_DIR/openwrt" > "$WORK_DIR/.openwrt_dir"

    # 创建内核备份（OpenWrt 补丁已应用，本地补丁未应用）
    # 这个备份用于 check 和 refresh 重置内核状态
    msg "创建内核备份..."
    rm -rf "$WORK_DIR/.kernel_backup"
    cp -r "$LINUX_DIR" "$WORK_DIR/.kernel_backup"
    success "备份已创建"

    echo -e "${BLUE}========================================${NC}"
    success "环境准备完成！"
    echo -e "${BLUE}========================================${NC}"
    echo ""
    msg "工作目录: $WORK_DIR"
    msg "OpenWrt: $WORK_DIR/openwrt"
    msg "内核: $LINUX_DIR"
    echo ""
    msg "下一步: $0 check $SYSTEM $KERNEL_VER"
}

# 检查补丁
do_check() {
    # 确保环境已准备
    if [ ! -f "$WORK_DIR/.linux_dir" ]; then
        msg "环境未准备，先执行 setup..."
        do_setup
    fi

    LINUX_DIR=$(cat "$WORK_DIR/.linux_dir")
    OPENWRT_DIR=$(cat "$WORK_DIR/.openwrt_dir")

    echo ""
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE}  检查本地补丁${NC}"
    echo -e "${BLUE}========================================${NC}"
    echo ""

    cd "$OPENWRT_DIR/$LINUX_DIR"

    # 创建备份（用于多次测试）
    if [ ! -d "$WORK_DIR/.kernel_backup" ]; then
        msg "创建内核备份（首次运行）..."
        cp -r "$OPENWRT_DIR/$LINUX_DIR" "$WORK_DIR/.kernel_backup"
    else
        msg "从备份恢复内核..."
        rm -rf "$OPENWRT_DIR/$LINUX_DIR"
        cp -r "$WORK_DIR/.kernel_backup" "$OPENWRT_DIR/$LINUX_DIR"
    fi
    cd "$OPENWRT_DIR/$LINUX_DIR"
    echo ""

    # 应用本地补丁
    msg "应用本地补丁..."
    echo ""

    local success=0
    local fail=0
    local failed_list=()

    for patch in $(ls "$LOCAL_PATCH_DIR"/*.patch 2>/dev/null | sort); do
        local name=$(basename "$patch")
        local patch_output

        # 先 dry-run 测试
        patch_output=$(patch -f -p1 --dry-run < "$patch" 2>&1)
        if [ $? -eq 0 ]; then
            # dry-run 成功，实际应用
            if patch -f -p1 < "$patch" > /dev/null 2>&1; then
                echo -e "  ${GREEN}✓${NC} $name"
                ((success++))
            else
                echo -e "  ${RED}✗${NC} $name (应用失败)"
                echo -e "${YELLOW}$patch_output${NC}" | sed 's/^/    /'
                failed_list+=("$name")
                ((fail++))
            fi
        else
            # dry-run 失败，显示详细错误
            echo -e "  ${RED}✗${NC} $name"
            echo -e "${YELLOW}$patch_output${NC}" | sed 's/^/    /'
            failed_list+=("$name")
            ((fail++))
        fi
    done

    # 结果
    echo ""
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE}  结果${NC}"
    echo -e "${BLUE}========================================${NC}"
    echo ""
    echo -e "  ${GREEN}通过: $success${NC}"
    echo -e "  ${RED}失败: $fail${NC}"
    echo ""

    if [ ${#failed_list[@]} -gt 0 ]; then
        echo -e "${RED}失败的补丁:${NC}"
        for p in "${failed_list[@]}"; do
            echo "  - $p"
        done
        echo ""
        msg "调试: $0 shell $SYSTEM $KERNEL_VER"
        msg "失败补丁详情:"
        for p in "${failed_list[@]}"; do
            msg "  cd \$LINUX_DIR && patch -p1 --dry-run < $LOCAL_PATCH_DIR/$p"
        done
        echo ""
    fi

    [ $fail -eq 0 ] && success "所有补丁检查通过！"
    return $fail
}

# 使用 quilt refresh 更新补丁
do_refresh() {
    if [ ! -f "$WORK_DIR/.linux_dir" ]; then
        msg "环境未准备，先执行 setup..."
        do_setup
    fi

    command -v quilt > /dev/null || error "quilt 未安装: sudo apt install quilt"

    LINUX_DIR=$(cat "$WORK_DIR/.linux_dir")
    OPENWRT_DIR=$(cat "$WORK_DIR/.openwrt_dir")

    echo ""
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE}  使用 quilt 更新补丁${NC}"
    echo -e "${BLUE}========================================${NC}"
    echo ""

    cd "$OPENWRT_DIR/$LINUX_DIR"

    # 重置到初始状态
    msg "重置内核到初始状态..."
    if [ -d "$WORK_DIR/.kernel_backup" ]; then
        cd "$OPENWRT_DIR"
        rm -rf "$LINUX_DIR"
        cp -r "$WORK_DIR/.kernel_backup" "$LINUX_DIR"
        cd "$LINUX_DIR"
    else
        warn "没有备份，可能无法完全重置"
    fi
    echo ""

    # 设置 quilt
    msg "配置 quilt..."
    mkdir -p patches
    export QUILT_PATCHES=patches

    # 复制本地补丁到 quilt
    for patch in $(ls "$LOCAL_PATCH_DIR"/*.patch 2>/dev/null | sort); do
        local name=$(basename "$patch")
        cp "$patch" "patches/$name"
        echo "$name" >> patches/series
    done
    echo ""

    # 应用所有补丁
    msg "应用所有补丁..."
    if ! quilt push -a 2>&1; then
        error "应用补丁失败，请检查"
    fi
    echo ""

    # 从顶部开始 refresh
    msg "刷新补丁..."
    while quilt top > /dev/null 2>&1; do
        local current=$(quilt top)
        msg "刷新: $current"
        quilt refresh "$current"
        quilt pop > /dev/null 2>&1 || break
    done
    echo ""

    # 复制回本地
    msg "复制更新后的补丁..."
    for patch in patches/*.patch; do
        local name=$(basename "$patch")
        cp "$patch" "$LOCAL_PATCH_DIR/$name"
        success "更新: $name"
    done
    echo ""

    success "补丁已更新！"
}

# 进入 shell
do_shell() {
    if [ ! -f "$WORK_DIR/.linux_dir" ]; then
        error "环境未准备: $0 setup $SYSTEM $KERNEL_VER"
    fi

    LINUX_DIR=$(cat "$WORK_DIR/.linux_dir")
    OPENWRT_DIR=$(cat "$WORK_DIR/.openwrt_dir")

    msg "进入内核源码目录"
    msg "退出: exit"
    echo ""

    cd "$OPENWRT_DIR/$LINUX_DIR"
    echo "当前目录: $(pwd)"
    exec bash
}

# 主入口
case "$CMD" in
    check)   do_check ;;
    setup)   do_setup ;;
    refresh) do_refresh ;;
    shell)   do_shell ;;
    clean)   do_clean ;;
    help|-h|--help) show_help ;;
    *)
        error "未知命令: $CMD\n用法: $0 help"
        ;;
esac
