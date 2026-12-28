#!/bin/bash

# 修改版本为编译日期，数字类型。
date_version=$(date +"%Y%m%d%H")
echo $date_version > version


# 修改默认IP
#sed -i 's/192.168.1.1/10.0.0.1/g' package/base-files/files/bin/config_generate

# 更改默认 Shell 为 zsh
# sed -i 's/\/bin\/ash/\/usr\/bin\/zsh/g' package/base-files/files/etc/passwd

# TTYD 免登录
#sed -i 's|/bin/login|/bin/login -f root|g' feeds/packages/utils/ttyd/files/ttyd.config

# 修正自动编译 openwet 时 rust 选项 导致错误
echo 修正自动编译 openwet 时 rust 选项 导致错误
# if grep -q -- '--set=llvm.download-ci-llvm=true' feeds/packages/lang/rust/Makefile; then
#     sed -i 's/--set=llvm\.download-ci-llvm=true/--set=llvm.download-ci-llvm="if-unchanged"/' feeds/packages/lang/rust/Makefile
# fi
# echo "替换完成！新内容："
# grep 'download-ci-llvm' feeds/packages/lang/rust/Makefile

# 另一个方法，添加	--ci false \ 参数欺骗系统不在 ci 环境，绕过验证
sed -i '/^\s*\$(\PYTHON) \$(\HOST_BUILD_DIR)\/x\.py \\/a\\t\t--ci false \\' feeds/packages/lang/rust/Makefile
echo 完成



# firstboot 添加删除 overlay 目录命令
# sed -i '/^#!\/bin\/sh/a\rm -rf /overlay/*' package/base-files/files/sbin/firstboot

# boot Makefile 添加机型

sed -i '/^# RK3568 boards$/a\
\
define U-Boot/nsy-g16-plus-rk3568\
  $(U-Boot/rk3568/Default)\
  NAME:=NSY G16 PLUS\
  BUILD_DEVICES:= \\\
    nsy_g16-plus\
endef' package/boot/uboot-rockchip/Makefile

sed -i '/^# RK3568 boards$/a\
\
define U-Boot/nsy-g68-plus-rk3568\
  $(U-Boot/rk3568/Default)\
  NAME:=NSY G68 PLUS\
  BUILD_DEVICES:= \\\
    nsy_g68-plus\
endef' package/boot/uboot-rockchip/Makefile

sed -i '/^# RK3568 boards$/a\
\
define U-Boot/bdy-g18-pro-rk3568\
  $(U-Boot/rk3568/Default)\
  NAME:=BDY G18 PRO\
  BUILD_DEVICES:= \\\
    bdy_g18-pro\
endef' package/boot/uboot-rockchip/Makefile

sed -i '/^UBOOT_TARGETS := \\/a\
  nsy-g16-plus-rk3568 \\\
  nsy-g68-plus-rk3568 \\\
  bdy-g18-pro-rk3568 \\' package/boot/uboot-rockchip/Makefile

# package/kernel/mt76/Makefile 修改wifi固件信息
sed -i '/[ \t]*\$([^)]*PKG_BUILD_DIR[^)]*)\/firmware\/mt7615_rom_patch\.bin[ \t]*\\$/a\
		.\/firmware\/mt7615e_rf.bin \\' package/kernel/mt76/Makefile
# 验证
sed -n '/[ \t]*$(PKG_BUILD_DIR)\/firmware\/mt7615_rom_patch.bin[ \t]*\\$/{p;n;p}' package/kernel/mt76/Makefile

sed -i '/[ \t]*$(PKG_BUILD_DIR)\/firmware\/mt7916_wa.bin[ \t]*\\$/c\
		.\/firmware\/mt7916_wa.bin \\' package/kernel/mt76/Makefile
sed -i '/[ \t]*$(PKG_BUILD_DIR)\/firmware\/mt7916_wm.bin[ \t]*\\$/c\
		.\/firmware\/mt7916_wm.bin \\' package/kernel/mt76/Makefile
sed -i '/[ \t]*$(PKG_BUILD_DIR)\/firmware\/mt7916_rom_patch.bin[ \t]*\\$/c\
		.\/firmware\/mt7916_rom_patch.bin \\' package/kernel/mt76/Makefile
sed -i '/[ \t]*\.\/firmware\/mt7916_rom_patch\.bin[ \t]*\\$/a\
		.\/firmware\/mt7916_eeprom.bin \\' package/kernel/mt76/Makefile

# target/linux/generic/config-6.6，config-6.12 启用 WIFI

CONFIGS6=("target/linux/generic/config-6.6" "target/linux/generic/config-6.12")

for cfg in "${CONFIGS6[@]}"; do
    if [ ! -f "$cfg" ]; then
        echo "[跳过] 文件不存在: $cfg" >&2
        continue
    fi
    
    sed -i -e 's/^# CONFIG_WEXT_CORE is not set$/CONFIG_WEXT_CORE=y/' \
           -e 's/^# CONFIG_WEXT_PRIV is not set$/CONFIG_WEXT_PRIV=y/' \
           -e 's/^# CONFIG_WEXT_PROC is not set$/CONFIG_WEXT_PROC=y/' \
           -e 's/^# CONFIG_WEXT_SPY is not set$/CONFIG_WEXT_SPY=y/' \
           -e 's/^# CONFIG_WIRELESS_EXT is not set$/CONFIG_WIRELESS_EXT=y/' "$cfg" && 
echo "[成功] 已修改: $cfg" || echo "[失败] 修改出错: $cfg"
done

# target/linux/rockchip/armv8/config-6.6 ，config-6.12启用 CONFIG_SWCONFIG=y

CONFIG_DIR="target/linux/rockchip/armv8"
CONFIG_PATTERN="$CONFIG_DIR/config-*"

for cfg in $CONFIG_PATTERN; do
    [ -f "$cfg" ] || continue
    echo CONFIG_KEYBOARD_ADC=y >> $cfg
    echo CONFIG_ROCKCHIP_SARADC=y >> $cfg
    #不设置时会编译错误
    echo "# CONFIG_CRYPTO_MANAGER_DISABLE_TESTS is not set" >> $cfg
    echo "# CONFIG_CRYPTO_MANAGER_EXTRA_TESTS is not set" >> $cfg
    #sed -i 's/^# CONFIG_SWCONFIG is not set$/CONFIG_SWCONFIG=y/' "$cfg"
done

# 添加机型

# 增加nsy_g68-plus
echo -e "\\ndefine Device/nsy_g68-plus
  \$(Device/rk3568)
  DEVICE_VENDOR := NSY
  DEVICE_MODEL := G68-PLUS
  SOC := rk3568
  DEVICE_DTS := rk3568-nsy-g68-plus
  UBOOT_DEVICE_NAME := nsy-g68-plus-rk3568
  BOOT_FLOW := pine64-img
  DEVICE_PACKAGES := kmod-switch-rtl8367b
endef
TARGET_DEVICES += nsy_g68-plus" >> target/linux/rockchip/image/armv8.mk


# 增加nsy_g16-plus
echo -e "\\ndefine Device/nsy_g16-plus
  \$(Device/rk3568)
  DEVICE_VENDOR := NSY
  DEVICE_MODEL := G16-PLUS
  SOC := rk3568
  DEVICE_DTS := rk3568-nsy-g16-plus
  UBOOT_DEVICE_NAME := nsy-g16-plus-rk3568
  BOOT_FLOW := pine64-img
  DEVICE_PACKAGES := kmod-mt7615-firmware kmod-switch-rtl8367b wpad-openssl
endef
TARGET_DEVICES += nsy_g16-plus" >> target/linux/rockchip/image/armv8.mk


# 增加bdy_g18-pro
echo -e "\\ndefine Device/bdy_g18-pro
  \$(Device/rk3568)
  DEVICE_VENDOR := BDY
  DEVICE_MODEL := G18-PRO
  SOC := rk3568
  DEVICE_DTS := rk3568-bdy-g18-pro
  UBOOT_DEVICE_NAME := bdy-g18-pro-rk3568
  BOOT_FLOW := pine64-img
  DEVICE_PACKAGES := kmod-mt7615-firmware kmod-switch-rtl8367b wpad-openssl
endef
TARGET_DEVICES += bdy_g18-pro" >> target/linux/rockchip/image/armv8.mk


# 下载 openclash 内核文件 
    #mkdir target/linux/rockchip/armv8/base-files/etc/openclash/core
    # Download clash_meta
    #META_URL="https://raw.githubusercontent.com/vernesong/OpenClash/core/master/meta/clash-linux-arm64.tar.gz"
    #wget -qO- $META_URL | tar xOvz > target/linux/rockchip/armv8/base-files/etc/openclash/core/clash_meta
    #chmod +x target/linux/rockchip/armv8/base-files/etc/openclash/core/clash_meta
    # Download GeoIP and GeoSite
    #wget -q https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geoip.dat -O target/linux/rockchip/armv8/base-files/etc/openclash/GeoIP.dat
    # wget -q https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geosite.dat -O target/linux/rockchip/armv8/base-files/etc/openclash/GeoSite.dat

# Themes
# git clone --depth=1 -b 18.06 https://github.com/jerrykuku/luci-theme-argon package/luci-theme-argon
# git clone --depth=1 https://github.com/jerrykuku/luci-app-argon-config package/luci-app-argon-config
# merge_package master https://github.com/coolsnowwolf/luci feeds/luci/themes themes/luci-theme-design


# 更改 Argon 主题背景
# rm -rf feeds/luci/themes/luci-theme-argon/htdocs/luci-static/argon/background/*
# cp -f $GITHUB_WORKSPACE/images/bg1.jpg feeds/luci/themes/luci-theme-argon/htdocs/luci-static/argon/img/bg1.jpg
# mkdir -p package/luci-theme-argon/htdocs/luci-static/argon/img
# cp -f $GITHUB_WORKSPACE/images/bg1.jpg package/luci-theme-argon/htdocs/luci-static/argon/img/bg1.jpg


# iStore
# git_sparse_clone main https://github.com/linkease/istore-ui app-store-ui
# git_sparse_clone main https://github.com/linkease/istore luci


# 修改 Makefile
# find package/*/ -maxdepth 2 -path "*/Makefile" | xargs -i sed -i 's/..\/..\/luci.mk/\$(TOPDIR)\/feeds\/luci\/luci.mk/g' {}
# find package/*/ -maxdepth 2 -path "*/Makefile" | xargs -i sed -i 's/..\/..\/lang\/golang\/golang-package.mk/\$(TOPDIR)\/feeds\/packages\/lang\/golang\/golang-package.mk/g' {}
# find package/*/ -maxdepth 2 -path "*/Makefile" | xargs -i sed -i 's/PKG_SOURCE_URL:=@GHREPO/PKG_SOURCE_URL:=https:\/\/github.com/g' {}
# find package/*/ -maxdepth 2 -path "*/Makefile" | xargs -i sed -i 's/PKG_SOURCE_URL:=@GHCODELOAD/PKG_SOURCE_URL:=https:\/\/codeload.github.com/g' {}


# samba解除root限制
# sed -i 's/invalid users = root/#&/g' feeds/packages/net/samba4/files/smb.conf.template



# 添加 gen_image_generic.sh 运行权限
# chmod +x scripts/gen_image_generic.sh

# 将 rtl8365mb 从 boot 级模块降级为普通模块：
# 默认 AutoLoad(...,1) 会把它放进 /etc/modules-boot.d，preinit 在 overlay 挂载前
# 就从只读 squashfs 加载原装模块，导致热替换 /lib/modules 下的 .ko 重启后不生效。
# 改为 AutoProbe 后由 procd 在 switch-root 之后加载（仍早于 netifd 起网络）。
# rootfs 在 eMMC 上、不依赖网络引导，降级无副作用。
sed -i 's/AUTOLOAD:=$(call AutoLoad,42,rtl8365mb,1)/AUTOLOAD:=$(call AutoProbe,42,rtl8365mb)/' package/kernel/linux/modules/netdevices.mk
grep -n "AutoProbe,42,rtl8365mb" package/kernel/linux/modules/netdevices.mk || echo "WARN: rtl8365mb AUTOLOAD 降级失败"

# 打上 patch 目录下的补丁
# 使用git apply 循环处理
echo :打 patch 目录下的补丁
for patch_file in patch/*.patch; do
    echo "Applying $patch_file using plaintext:"
    git apply --stat "$patch_file"
    git apply --check "$patch_file" || { echo "Error checking $patch_file"; continue; }
    git apply "$patch_file" && echo "Applied successfully" || echo "Application failed"
done


