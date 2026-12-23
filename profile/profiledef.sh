#!/usr/bin/env bash
# shellcheck disable=SC2034
iso_name="qorch"
iso_label="QORCH"
iso_publisher="qorch"
iso_application="qorch - Arch Linux Installer"
iso_version="$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y.%m.%d)"
install_dir="arch"
# live 的根是 overlay，upperdir 落在 tmpfs cowspace 上，默认只有 256MB。
# 完整 doubao 运行时 338MB（qorch 已经不内置，留作历史说明） + 解压临时文件会让 256MB 直接写爆
# （No space left on device、sandbox 解压失败 extract_failed_write_entry）。
# 实测 3G 足够跑完登录 + -p + archinstall。
kernel_params_x86_64="cow_spacesize=3G"
bootmodes=('uefi.systemd-boot')
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
# zstd 而非 xz：构建快 5 倍，体积大一点，演示与日常迭代更划算
airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '19' '-b' '1M')
bootstrap_tarball_compression=('zstd' '-c' '-T0' '--auto-threads=logical' '--long' '-19')
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/etc/gshadow"]="0:0:400"
  ["/root"]="0:0:750"
  ["/root/customize_airootfs.sh"]="0:0:755"
  ["/usr/local/bin/qorch-engines"]="0:0:755"
  ["/usr/local/bin/qrgen.js"]="0:0:644"
  ["/usr/local/bin/qorch-wizard"]="0:0:755"
  ["/usr/local/lib/qorch/probe.sh"]="0:0:755"
  ["/usr/local/lib/qorch/plan.sh"]="0:0:755"
)
