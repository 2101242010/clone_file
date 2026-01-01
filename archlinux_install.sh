#!/usr/bin/env bash

# ============================================
# Arch Linux 全自动安装脚本
# 作者：自动生成
# 版本：v5.0
# 支持：GPT/UEFI + MBR/BIOS + WiFi连接
# 功能：桌面环境 + 显卡驱动 + 清华源
# ============================================

set -euo pipefail

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
WHITE='\033[1;37m'
NC='\033[0m' # No Color

# 全局变量
partition_type=""
boot_mode=""
install_disk=""
username=""
password=""
hostname=""
desktop_environment=""
gpu_driver=""
install_de_flag=false
install_gpu_flag=false
wifi_ssid=""
wifi_password=""
use_wifi=false

# 日志函数
log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }
log_step() { echo -e "${PURPLE}[STEP]${NC} $1"; }
log_config() { echo -e "${CYAN}[CONFIG]${NC} $1"; }
log_network() { echo -e "${WHITE}[NETWORK]${NC} $1"; }

# 检查是否是root用户
check_root() {
    if [[ $EUID -ne 0 ]]; then
        log_error "请使用root用户运行此脚本！"
        exit 1
    fi
}

# 检查网络连接
check_network() {
    log_info "检查网络连接..."
    
    # 首先检查有线连接
    if ip link show | grep -q "state UP" && ! ip link show | grep "wlp\|wlan" | grep -q "state UP"; then
        log_success "检测到有线网络连接"
        return 0
    fi
    
    # 检查是否有WiFi接口
    if ! ip link show | grep -q "wlp\|wlan"; then
        log_error "未检测到网络接口！请确保已连接网线或有WiFi设备"
        return 1
    fi
    
    # 如果有WiFi接口但没有活动连接
    log_warning "未检测到有线网络连接，将使用WiFi连接"
    return 2
}

# 安装WiFi工具
install_wifi_tools() {
    log_info "安装WiFi连接工具..."
    
    # 检查是否已安装iwd
    if ! command -v iwctl &> /dev/null; then
        pacman -Sy --noconfirm iwd
    fi
    
    # 启动iwd服务
    systemctl start iwd
    systemctl enable iwd
    
    log_success "WiFi工具安装完成"
}

# 扫描可用的WiFi网络
scan_wifi_networks() {
    log_info "正在扫描WiFi网络..."
    
    # 获取无线网卡名称
    local wifi_device=$(ip link show | grep -E "wlp|wlan" | head -1 | cut -d: -f2 | tr -d ' ')
    
    if [[ -z "$wifi_device" ]]; then
        log_error "未找到无线网卡！"
        return 1
    fi
    
    # 开启无线网卡
    ip link set "$wifi_device" up
    
    # 等待无线网卡启动
    sleep 2
    
    # 扫描网络
    local scan_result=$(iwctl station "$wifi_device" scan)
    sleep 3
    
    # 获取网络列表
    local networks=$(iwctl station "$wifi_device" get-networks)
    
    if [[ -z "$networks" ]] || [[ "$networks" == *"No networks"* ]]; then
        log_error "未扫描到任何WiFi网络！"
        return 1
    fi
    
    # 显示网络列表
    echo ""
    echo "=========================================="
    echo "           可用WiFi网络列表"
    echo "=========================================="
    echo "$networks"
    echo "=========================================="
    echo ""
    
    return 0
}

# 连接WiFi网络
connect_to_wifi() {
    log_info "配置WiFi连接..."
    
    # 获取无线网卡名称
    local wifi_device=$(ip link show | grep -E "wlp|wlan" | head -1 | cut -d: -f2 | tr -d ' ')
    
    if [[ -z "$wifi_device" ]]; then
        log_error "未找到无线网卡！"
        return 1
    fi
    
    echo ""
    echo "=========================================="
    echo "           WiFi连接配置"
    echo "=========================================="
    
    # 输入WiFi SSID
    read -rp "请输入WiFi网络名称 (SSID): " wifi_ssid
    
    if [[ -z "$wifi_ssid" ]]; then
        log_error "WiFi名称不能为空！"
        return 1
    fi
    
    # 输入WiFi密码
    read -rsp "请输入WiFi密码 (输入时不会显示): " wifi_password
    echo ""
    
    # 使用iwd连接WiFi
    log_info "正在连接WiFi网络: $wifi_ssid"
    
    # 创建iwd连接命令
    local connect_cmd="station $wifi_device connect \"$wifi_ssid\""
    
    if [[ -n "$wifi_password" ]]; then
        # 如果有密码，使用密码连接
        echo -e "$wifi_password" | iwctl $connect_cmd --passphrase
    else
        # 如果没有密码，直接连接
        iwctl $connect_cmd
    fi
    
    # 等待连接建立
    sleep 5
    
    # 检查连接状态
    if iwctl station "$wifi_device" show | grep -q "connected"; then
        log_success "成功连接到WiFi网络: $wifi_ssid"
        
        # 获取IP地址
        if dhcpcd "$wifi_device" &> /dev/null; then
            local ip_addr=$(ip addr show "$wifi_device" | grep -oP 'inet \K[\d.]+')
            log_success "已获取IP地址: $ip_addr"
        fi
        
        # 测试网络连接
        if ping -c 3 archlinux.org &> /dev/null; then
            log_success "网络连接测试通过"
            return 0
        else
            log_warning "连接到WiFi但无法访问互联网"
            return 0  # 仍然返回成功，因为连接已建立
        fi
    else
        log_error "连接到WiFi网络失败！"
        return 1
    fi
}

# 配置网络（WiFi或有线）
configure_network() {
    log_step "配置网络连接..."
    
    # 检查网络状态
    if check_network; then
        log_success "有线网络连接正常"
        use_wifi=false
        return 0
    fi
    
    local network_status=$?
    
    if [[ $network_status -eq 2 ]]; then
        # 需要WiFi连接
        use_wifi=true
        
        # 安装WiFi工具
        install_wifi_tools
        
        # 扫描WiFi网络
        if ! scan_wifi_networks; then
            echo ""
            echo "是否手动输入WiFi网络？"
            echo "1) 是"
            echo "2) 否，重新扫描"
            echo "3) 退出安装"
            read -rp "请输入选择 (1-3): " wifi_choice
            
            case $wifi_choice in
                1)
                    # 手动输入网络信息
                    ;;
                2)
                    scan_wifi_networks
                    ;;
                3)
                    log_error "安装已取消"
                    exit 1
                    ;;
                *)
                    log_error "无效选择！"
                    exit 1
                    ;;
            esac
        fi
        
        # 连接WiFi
        if ! connect_to_wifi; then
            log_error "网络连接失败，无法继续安装！"
            exit 1
        fi
    else
        log_error "网络连接失败！"
        exit 1
    fi
    
    log_success "网络配置完成"
}

# WiFi配置chroot脚本
setup_wifi_in_chroot() {
    if [[ "$use_wifi" == true ]] && [[ -n "$wifi_ssid" ]]; then
        log_info "配置系统WiFi连接..."
        
        # 创建WiFi配置目录
        mkdir -p /mnt/etc/iwd/
        
        # 创建WiFi配置文件
        cat > /mnt/etc/iwd/main.conf << EOF
[General]
EnableNetworkConfiguration=true

[Network]
NameResolvingService=systemd
EOF
        
        # 创建网络配置文件
        cat > /mnt/etc/iwd/$wifi_ssid.psk << EOF
[Security]
PreSharedKey=$wifi_password

[Settings]
AutoConnect=true
EOF
        
        # 设置文件权限
        chmod 600 /mnt/etc/iwd/$wifi_ssid.psk
        
        log_success "WiFi配置已保存到新系统"
    fi
}

# 同步系统时间
sync_time() {
    log_info "同步系统时间..."
    timedatectl set-ntp true
    sleep 2
    
    # 等待网络时间同步
    for i in {1..10}; do
        if timedatectl status | grep -q "synchronized: yes"; then
            log_success "系统时间已同步 (NTP)"
            return 0
        fi
        sleep 1
    done
    
    log_warning "NTP时间同步可能需要更长时间，继续安装..."
    hwclock --hctosys
    log_success "已使用硬件时钟同步时间"
}

# 获取磁盘信息
show_disks() {
    log_info "可用磁盘列表："
    lsblk -f
    echo ""
}

# 检测GPU类型
detect_gpu() {
    log_info "检测显卡类型..."
    
    if lspci | grep -i "nvidia" &> /dev/null; then
        echo "nvidia"
    elif lspci | grep -i "amd" &> /dev/null; then
        echo "amd"
    elif lspci | grep -i "intel" &> /dev/null; then
        echo "intel"
    else
        echo "unknown"
    fi
}

# 检查系统启动模式
check_boot_mode() {
    if [[ -d /sys/firmware/efi/efivars ]]; then
        echo "uefi"
    else
        echo "bios"
    fi
}

# 设置清华源镜像
setup_mirrors() {
    log_info "设置清华源镜像..."
    
    # 备份原有镜像源
    cp /etc/pacman.d/mirrorlist /etc/pacman.d/mirrorlist.backup
    
    # 创建新的镜像源文件
    cat > /etc/pacman.d/mirrorlist << EOF
# 清华大学镜像源
Server = https://mirrors.tuna.tsinghua.edu.cn/archlinux/\$repo/os/\$arch
EOF
    
    # 为chroot后的系统也创建镜像源配置
    mkdir -p /mnt/etc/pacman.d/
    cat > /mnt/etc/pacman.d/mirrorlist << EOF
# 清华大学镜像源
Server = https://mirrors.tuna.tsinghua.edu.cn/archlinux/\$repo/os/\$arch
EOF
    
    # 更新pacman配置
    sed -i 's/^#Color/Color/' /etc/pacman.conf
    sed -i 's/^#ParallelDownloads/ParallelDownloads/' /etc/pacman.conf
    sed -i '/^ParallelDownloads/ s/=.*/=10/' /etc/pacman.conf
    
    # 添加archlinuxcn源（中国用户软件源）
    cat >> /etc/pacman.conf << EOF

[archlinuxcn]
Server = https://mirrors.tuna.tsinghua.edu.cn/archlinuxcn/\$arch
EOF
    
    # 复制pacman配置到目标系统
    cp /etc/pacman.conf /mnt/etc/pacman.conf
    
    log_success "清华源镜像已设置"
}

# 磁盘分区 - GPT (UEFI)
partition_disk_gpt() {
    local disk=$1
    
    log_info "使用GPT分区表（UEFI模式）..."
    
    # 清除磁盘签名
    sgdisk -Z "$disk"
    
    # 创建GPT分区表
    sgdisk -o "$disk"
    
    # 创建EFI分区 (512MB)
    sgdisk -n 1:0:+512M -t 1:ef00 -c 1:"EFI System" "$disk"
    
    # 创建交换分区 (根据内存大小决定)
    local mem_size=$(free -g | awk '/Mem:/ {print $2}')
    local swap_size=$((mem_size < 16 ? mem_size + 1 : 8))
    sgdisk -n 2:0:+${swap_size}G -t 2:8200 -c 2:"Linux swap" "$disk"
    
    # 创建根分区 (剩余所有空间)
    sgdisk -n 3:0:0 -t 3:8304 -c 3:"Linux x86-64 root (/)" "$disk"
    
    # 刷新分区表
    partprobe "$disk"
    
    log_success "GPT分区完成"
    
    # 设置分区变量
    BOOT_PART="${disk}1"
    SWAP_PART="${disk}2"
    ROOT_PART="${disk}3"
}

# 磁盘分区 - MBR (BIOS)
partition_disk_mbr() {
    local disk=$1
    
    log_info "使用MBR分区表（BIOS模式）..."
    
    # 获取内存大小用于交换分区
    local mem_size=$(free -g | awk '/Mem:/ {print $2}')
    local swap_size=$((mem_size < 16 ? mem_size + 1 : 8))
    
    # 清除分区表
    dd if=/dev/zero of="$disk" bs=512 count=1 conv=notrunc
    
    # 创建MBR分区表
    echo -e "o\nn\np\n1\n\n+512M\nn\np\n2\n\n+${swap_size}G\nt\n2\n82\nn\np\n3\n\n\nw" | fdisk "$disk"
    
    # 重新读取分区表
    partprobe "$disk"
    
    # 设置分区变量
    if [[ "$disk" =~ "nvme" ]] || [[ "$disk" =~ "mmcblk" ]]; then
        BOOT_PART="${disk}p1"
        SWAP_PART="${disk}p2"
        ROOT_PART="${disk}p3"
    else
        BOOT_PART="${disk}1"
        SWAP_PART="${disk}2"
        ROOT_PART="${disk}3"
    fi
    
    log_success "MBR分区完成"
}

# 格式化分区
format_partitions() {
    log_info "开始格式化分区..."
    
    # 格式化引导分区
    if [[ "$partition_type" == "gpt" ]]; then
        mkfs.fat -F32 "$BOOT_PART"
        log_success "EFI分区已格式化"
    else
        mkfs.ext4 "$BOOT_PART"
        log_success "BIOS引导分区已格式化"
    fi
    
    # 格式化交换分区
    mkswap "$SWAP_PART"
    swapon "$SWAP_PART"
    log_success "交换分区已激活"
    
    # 格式化根分区
    mkfs.ext4 "$ROOT_PART"
    log_success "根分区已格式化"
}

# 挂载分区
mount_partitions() {
    log_info "挂载分区..."
    
    # 挂载根分区
    mount "$ROOT_PART" /mnt
    
    # 创建并挂载引导目录
    if [[ "$partition_type" == "gpt" ]]; then
        mkdir -p /mnt/boot/efi
        mount "$BOOT_PART" /mnt/boot/efi
    else
        mkdir -p /mnt/boot
        mount "$BOOT_PART" /mnt/boot
    fi
    
    log_success "分区挂载完成"
}

# 安装基本系统
install_base_system() {
    log_info "开始安装基本系统..."
    
    # 设置清华源镜像
    setup_mirrors
    
    # 基础包列表
    local base_packages="base base-devel linux linux-firmware linux-headers"
    base_packages+=" networkmanager network-manager-applet"
    
    # 根据网络类型添加工具
    if [[ "$use_wifi" == true ]]; then
        base_packages+=" iwd wpa_supplicant wireless_tools netctl"
        log_info "已添加WiFi支持包"
    fi
    
    base_packages+=" sudo nano vim git wget curl bash-completion"
    base_packages+=" htop neofetch man-db man-pages"
    base_packages+=" openssh rsync cronie"
    base_packages+=" ntfs-3g exfat-utils fuse fuse2"
    base_packages+=" xdg-user-dirs xdg-utils"
    base_packages+=" pulseaudio pulseaudio-alsa alsa-utils"
    base_packages+=" noto-fonts noto-fonts-cjk noto-fonts-emoji ttf-dejavu"
    
    # 根据分区类型安装引导程序
    if [[ "$partition_type" == "gpt" ]]; then
        base_packages+=" grub efibootmgr dosfstools"
    else
        base_packages+=" grub"
    fi
    
    # 安装微码
    base_packages+=" amd-ucode intel-ucode"
    
    # 安装基础包
    pacstrap /mnt $base_packages
    
    # 配置WiFi（如果需要）
    setup_wifi_in_chroot
    
    log_success "基本系统安装完成"
}

# 生成fstab
generate_fstab() {
    log_info "生成fstab文件..."
    genfstab -U /mnt >> /mnt/etc/fstab
    log_success "fstab文件已生成"
}

# 安装并配置GRUB引导
install_grub() {
    local disk=$1
    
    log_info "安装GRUB引导程序..."
    
    if [[ "$partition_type" == "gpt" ]]; then
        # UEFI模式安装GRUB
        arch-chroot /mnt grub-install --target=x86_64-efi \
            --efi-directory=/boot/efi \
            --bootloader-id=GRUB \
            --recheck
    else
        # BIOS模式安装GRUB
        arch-chroot /mnt grub-install --target=i386-pc \
            --recheck "$disk"
    fi
    
    # 生成GRUB配置文件
    arch-chroot /mnt grub-mkconfig -o /boot/grub/grub.cfg
    
    log_success "GRUB引导程序安装完成"
}

# 安装桌面环境
install_desktop_environment() {
    log_info "安装桌面环境: $desktop_environment"
    
    local de_packages="xorg xorg-server xorg-xinit xorg-xrandr xorg-xset"
    de_packages+=" mesa mesa-utils"
    de_packages+=" xdg-utils"
    
    case $desktop_environment in
        "kde")
            de_packages+=" plasma-meta kde-applications-meta"
            de_packages+=" sddm sddm-kcm"
            display_manager="sddm"
            ;;
        "gnome")
            de_packages+=" gnome gnome-extra gnome-tweaks"
            de_packages+=" gdm"
            display_manager="gdm"
            ;;
        "xfce")
            de_packages+=" xfce4 xfce4-goodies xfce4-terminal"
            de_packages+=" lightdm lightdm-gtk-greeter lightdm-settings"
            display_manager="lightdm"
            ;;
        "cinnamon")
            de_packages+=" cinnamon cinnamon-translations nemo-fileroller"
            de_packages+=" lightdm lightdm-gtk-greeter"
            display_manager="lightdm"
            ;;
        "mate")
            de_packages+=" mate mate-extra mate-media"
            de_packages+=" lightdm lightdm-gtk-greeter"
            display_manager="lightdm"
            ;;
        "lxqt")
            de_packages+=" lxqt breeze-icons oxygen-icons"
            de_packages+=" sddm"
            display_manager="sddm"
            ;;
        "deepin")
            de_packages+=" deepin deepin-extra"
            de_packages+=" lightdm"
            display_manager="lightdm"
            ;;
    esac
    
    # 安装桌面环境包
    arch-chroot /mnt pacman -S --noconfirm --needed $de_packages
    
    # 启用显示管理器
    arch-chroot /mnt systemctl enable $display_manager
    
    log_success "桌面环境安装完成"
}

# 安装显卡驱动
install_gpu_driver() {
    log_info "安装显卡驱动: $gpu_driver"
    
    local driver_packages=""
    
    case $gpu_driver in
        "nvidia")
            # NVIDIA专有驱动
            driver_packages="nvidia nvidia-utils nvidia-settings nvidia-prime"
            # 32位库支持（用于Steam等）
            driver_packages+=" lib32-nvidia-utils"
            ;;
        "nvidia-open")
            # NVIDIA开源驱动
            driver_packages="nvidia-open nvidia-utils nvidia-settings"
            driver_packages+=" lib32-nvidia-utils"
            ;;
        "amd")
            # AMD开源驱动
            driver_packages="mesa vulkan-radeon lib32-mesa lib32-vulkan-radeon"
            driver_packages+=" xf86-video-amdgpu"
            ;;
        "intel")
            # Intel驱动
            driver_packages="mesa vulkan-intel lib32-mesa lib32-vulkan-intel"
            driver_packages+=" intel-media-driver libva-intel-driver"
            driver_packages+=" xf86-video-intel"
            ;;
        "vmware")
            # 虚拟机驱动
            driver_packages="xf86-video-vmware xf86-input-vmmouse"
            ;;
        "virtualbox")
            # VirtualBox驱动
            driver_packages="virtualbox-guest-utils virtualbox-guest-modules-arch"
            ;;
    esac
    
    # 安装驱动包
    if [[ -n "$driver_packages" ]]; then
        arch-chroot /mnt pacman -S --noconfirm --needed $driver_packages
        
        # 对于NVIDIA驱动，需要配置initramfs
        if [[ "$gpu_driver" == "nvidia" ]] || [[ "$gpu_driver" == "nvidia-open" ]]; then
            arch-chroot /mnt mkinitcpio -P
        fi
        
        # 对于VirtualBox，需要启用服务
        if [[ "$gpu_driver" == "virtualbox" ]]; then
            arch-chroot /mnt systemctl enable vboxservice
        fi
    fi
    
    log_success "显卡驱动安装完成"
}

# 安装常用软件
install_additional_software() {
    log_info "安装常用软件..."
    
    local software_packages=""
    
    # 浏览器
    software_packages+=" firefox firefox-i18n-zh-cn chromium"
    
    # 办公软件
    software_packages+=" libreoffice-fresh libreoffice-fresh-zh-cn"
    software_packages+=" okular gimp inkscape"
    
    # 多媒体
    software_packages+=" vlc ffmpeg audacity"
    software_packages+=" gst-plugins-good gst-plugins-bad gst-plugins-ugly"
    
    # 开发工具
    software_packages+=" code python python-pip nodejs npm"
    software_packages+=" docker docker-compose"
    
    # 系统工具
    software_packages+=" timeshift bleachbit"
    software_packages+=" gnome-disk-utility gparted"
    software_packages+=" fcitx5 fcitx5-configtool fcitx5-chinese-addons fcitx5-gtk fcitx5-qt"
    
    # 网络工具
    software_packages+=" transmission-qt qbittorrent"
    software_packages+=" telegram-desktop"
    
    # 游戏
    software_packages+=" steam"
    
    # 安装软件包
    arch-chroot /mnt pacman -S --noconfirm --needed $software_packages
    
    # 启用Docker服务
    arch-chroot /mnt systemctl enable docker
    
    # 添加用户到docker组
    arch-chroot /mnt usermod -aG docker "$username"
    
    log_success "常用软件安装完成"
}

# 配置网络管理器（WiFi支持）
configure_network_manager() {
    log_info "配置网络管理器..."
    
    # 确保NetworkManager配置文件存在
    mkdir -p /mnt/etc/NetworkManager/conf.d/
    
    # 创建NetworkManager配置
    cat > /mnt/etc/NetworkManager/conf.d/wifi.conf << EOF
[device]
wifi.backend=iwd
EOF
    
    # 如果使用WiFi，配置自动连接
    if [[ "$use_wifi" == true ]] && [[ -n "$wifi_ssid" ]]; then
        # 创建NetworkManager连接配置
        mkdir -p /mnt/etc/NetworkManager/system-connections/
        
        cat > "/mnt/etc/NetworkManager/system-connections/$wifi_ssid.nmconnection" << EOF
[connection]
id=$wifi_ssid
uuid=$(uuidgen)
type=wifi
interface-name=*

[wifi]
mode=infrastructure
ssid=$wifi_ssid

[wifi-security]
key-mgmt=wpa-psk
psk=$wifi_password

[ipv4]
method=auto

[ipv6]
addr-gen-mode=stable-privacy
method=auto

[proxy]
EOF
        
        # 设置正确的权限
        chmod 600 "/mnt/etc/NetworkManager/system-connections/$wifi_ssid.nmconnection"
        
        log_success "WiFi网络配置已保存"
    fi
    
    log_success "网络管理器配置完成"
}

# 用户配置
configure_user() {
    local username=$1
    local desktop=$2
    
    log_info "配置用户环境..."
    
    # 创建用户目录
    arch-chroot /mnt sudo -u $username xdg-user-dirs-update
    
    # 创建桌面环境启动脚本
    if [[ "$desktop" != "none" ]]; then
        cat > /mnt/home/$username/.xinitrc << EOF
#!/bin/bash

# 根据选择的桌面环境启动
case "$desktop" in
    kde)
        exec startplasma-x11
        ;;
    gnome)
        exec gnome-session
        ;;
    xfce)
        exec startxfce4
        ;;
    cinnamon)
        exec cinnamon-session
        ;;
    mate)
        exec mate-session
        ;;
    lxqt)
        exec startlxqt
        ;;
    deepin)
        exec startdde
        ;;
    *)
        # 默认使用startx
        exec $desktop
        ;;
esac
EOF
        
        arch-chroot /mnt chown $username:$username /home/$username/.xinitrc
        arch-chroot /mnt chmod +x /home/$username/.xinitrc
    fi
    
    # 配置中文输入法
    cat > /mnt/home/$username/.pam_environment << EOF
GTK_IM_MODULE DEFAULT=fcitx
QT_IM_MODULE  DEFAULT=fcitx
XMODIFIERS    DEFAULT=@im=fcitx
SDL_IM_MODULE DEFAULT=fcitx
EOF
    
    arch-chroot /mnt chown $username:$username /home/$username/.pam_environment
    
    log_success "用户环境配置完成"
}

# chroot后的主配置
chroot_configuration() {
    local hostname=$1
    local username=$2
    local password=$3
    
    log_step "开始chroot配置..."
    
    # 创建chroot脚本
    cat > /mnt/chroot_main.sh << EOF
#!/bin/bash
set -euo pipefail

# 设置时区
ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime
hwclock --systohc

# 本地化设置
echo "en_US.UTF-8 UTF-8" >> /etc/locale.gen
echo "zh_CN.UTF-8 UTF-8" >> /etc/locale.gen
locale-gen
echo "LANG=en_US.UTF-8" > /etc/locale.conf

# 网络配置
echo "$hostname" > /etc/hostname
cat > /etc/hosts << HOSTS
127.0.0.1   localhost
::1         localhost
127.0.1.1   $hostname.localdomain $hostname
HOSTS

# 设置root密码
echo "root:$password" | chpasswd

# 创建新用户
useradd -m -G wheel,storage,power,audio,video,network -s /bin/bash "$username"
echo "$username:$password" | chpasswd

# 配置sudo
echo "%wheel ALL=(ALL:ALL) ALL" >> /etc/sudoers
sed -i 's/^# %wheel/%wheel/' /etc/sudoers

# 启用NetworkManager和iwd
systemctl enable NetworkManager
systemctl enable iwd
systemctl enable sshd
systemctl enable cronie

# 安装archlinuxcn密钥
pacman -Sy --noconfirm archlinuxcn-keyring

# 清理缓存
pacman -Scc --noconfirm

# 创建完成标志
touch /etc/arch-install-complete

exit 0
EOF
    
    # 执行chroot主脚本
    chmod +x /mnt/chroot_main.sh
    arch-chroot /mnt /chroot_main.sh
    rm /mnt/chroot_main.sh
    
    # 配置网络管理器
    configure_network_manager
    
    # 安装桌面环境
    if [[ "$install_de_flag" == true ]] && [[ "$desktop_environment" != "none" ]]; then
        install_desktop_environment
    fi
    
    # 安装显卡驱动
    if [[ "$install_gpu_flag" == true ]] && [[ "$gpu_driver" != "none" ]]; then
        install_gpu_driver
    fi
    
    # 安装附加软件
    if [[ "$install_de_flag" == true ]]; then
        install_additional_software
        configure_user "$username" "$desktop_environment"
    fi
    
    log_success "chroot配置完成"
}

# 安装后清理
post_install_cleanup() {
    log_info "进行安装后清理..."
    
    # 卸载分区
    umount -R /mnt 2>/dev/null || true
    swapoff -a 2>/dev/null || true
    
    log_success "清理完成"
}

# 显示安装完成信息
show_completion_message() {
    local hostname=$1
    
    echo ""
    echo "=========================================="
    echo "      Arch Linux 安装完成！"
    echo "=========================================="
    echo ""
    echo "安装摘要："
    echo "分区类型：$partition_type"
    echo "启动模式：$boot_mode"
    echo "主机名：$hostname"
    echo "用户名：$username"
    echo "网络连接：$( [[ "$use_wifi" == true ]] && echo "WiFi ($wifi_ssid)" || echo "有线" )"
    echo "镜像源：清华大学镜像源"
    
    if [[ "$install_de_flag" == true ]]; then
        echo "桌面环境：$desktop_environment"
    else
        echo "桌面环境：无（仅命令行）"
    fi
    
    if [[ "$install_gpu_flag" == true ]]; then
        echo "显卡驱动：$gpu_driver"
    fi
    
    echo ""
    echo "=========================================="
    echo ""
    echo "安装已完成！请执行以下操作："
    echo ""
    echo "1. 重启计算机："
    echo "   umount -R /mnt  # 如果尚未卸载"
    echo "   reboot"
    echo ""
    echo "2. 首次启动后："
    
    if [[ "$use_wifi" == true ]]; then
        echo "   - WiFi连接 '$wifi_ssid' 已配置"
        echo "   - 系统将自动连接WiFi网络"
    fi
    
    if [[ "$install_de_flag" == true ]]; then
        echo "   - 系统将自动进入桌面环境"
        echo "   - 使用用户名 '$username' 登录"
        echo "   - 建议更新系统：sudo pacman -Syu"
    else
        echo "   - 使用用户名 '$username' 登录"
        echo "   - 安装桌面环境（可选）："
        echo "     sudo pacman -S xorg plasma kde-applications"
        echo "     sudo systemctl enable sddm"
        echo "     reboot"
    fi
    
    echo ""
    echo "3. 后续优化："
    echo "   - 安装AUR助手：yay 或 paru"
    echo "   - 配置系统备份：timeshift"
    echo "   - 调整桌面设置"
    echo ""
    
    if [[ "$use_wifi" == true ]]; then
        echo "4. WiFi网络信息："
        echo "   SSID: $wifi_ssid"
        echo "   密码: [已保存]"
        echo ""
    fi
    
    log_success "安装脚本执行完成！"
}

# 主函数
main() {
    clear
    
    echo "=========================================="
    echo "    Arch Linux 全自动安装脚本 v5.0"
    echo "=========================================="
    echo "  支持：GPT/UEFI 或 MBR/BIOS"
    echo "  功能：WiFi连接 + 桌面环境 + 显卡驱动"
    echo "  镜像：清华大学镜像源"
    echo "=========================================="
    echo ""
    
    # 检查环境
    check_root
    
    # 配置网络连接（有线或WiFi）
    configure_network
    
    # 同步系统时间
    sync_time
    
    # 检测启动模式和GPU
    boot_mode=$(check_boot_mode)
    detected_gpu=$(detect_gpu)
    
    log_config "检测到启动模式: $boot_mode"
    log_config "检测到显卡类型: $detected_gpu"
    
    # 显示磁盘信息
    show_disks
    
    # 用户输入 - 磁盘选择
    read -rp "请输入要安装的磁盘（例如：/dev/sda）: " install_disk
    
    if [[ ! -b "$install_disk" ]]; then
        log_error "磁盘 $install_disk 不存在！"
        exit 1
    fi
    
    # 用户输入 - 分区类型
    echo ""
    echo "请选择分区表类型："
    echo "1) GPT (UEFI启动，现代计算机推荐)"
    echo "2) MBR (BIOS启动，旧计算机兼容)"
    read -rp "请输入选择 (1-2): " partition_choice
    
    case $partition_choice in
        1)
            partition_type="gpt"
            log_config "选择GPT分区表 (UEFI)"
            ;;
        2)
            partition_type="mbr"
            log_config "选择MBR分区表 (BIOS)"
            ;;
        *)
            log_error "无效选择！"
            exit 1
            ;;
    esac
    
    # 检查分区类型与启动模式是否匹配
    if [[ "$boot_mode" == "uefi" && "$partition_type" == "mbr" ]]; then
        log_warning "警告：UEFI启动模式建议使用GPT分区表！"
        read -rp "是否继续？(y/N): " continue_install
        if [[ ! "$continue_install" =~ ^[Yy]$ ]]; then
            exit 0
        fi
    fi
    
    # 用户输入 - 系统配置
    echo ""
    read -rp "请输入主机名: " hostname
    read -rp "请输入用户名: " username
    read -rsp "请输入密码: " password
    echo ""
    read -rsp "请确认密码: " password_confirm
    echo ""
    
    if [[ "$password" != "$password_confirm" ]]; then
        log_error "两次输入的密码不一致！"
        exit 1
    fi
    
    # 用户输入 - 桌面环境选择
    echo ""
    echo "是否安装桌面环境？"
    echo "1) 是（推荐桌面使用）"
    echo "2) 否（仅命令行，服务器使用）"
    read -rp "请输入选择 (1-2): " de_choice
    
    if [[ "$de_choice" == "1" ]]; then
        install_de_flag=true
        echo ""
        echo "请选择桌面环境："
        echo "1) KDE Plasma (推荐，功能完整)"
        echo "2) GNOME (现代，简洁)"
        echo "3) XFCE (轻量，快速)"
        echo "4) Cinnamon (传统，易用)"
        echo "5) MATE (经典，稳定)"
        echo "6) LXQt (极轻量)"
        echo "7) Deepin (美观，中国化)"
        echo "8) 跳过（不安装桌面）"
        read -rp "请输入选择 (1-8): " de_type
        
        case $de_type in
            1) desktop_environment="kde" ;;
            2) desktop_environment="gnome" ;;
            3) desktop_environment="xfce" ;;
            4) desktop_environment="cinnamon" ;;
            5) desktop_environment="mate" ;;
            6) desktop_environment="lxqt" ;;
            7) desktop_environment="deepin" ;;
            8) 
                desktop_environment="none"
                install_de_flag=false
                ;;
            *)
                log_error "无效选择！"
                exit 1
                ;;
        esac
    else
        desktop_environment="none"
        install_de_flag=false
    fi
    
    # 用户输入 - 显卡驱动选择
    echo ""
    echo "是否安装显卡驱动？"
    echo "1) 自动安装（根据检测到的硬件）"
    echo "2) 手动选择"
    echo "3) 跳过（稍后手动安装）"
    read -rp "请输入选择 (1-3): " gpu_choice
    
    if [[ "$gpu_choice" == "1" ]]; then
        install_gpu_flag=true
        case $detected_gpu in
            nvidia) gpu_driver="nvidia" ;;
            amd) gpu_driver="amd" ;;
            intel) gpu_driver="intel" ;;
            *) 
                log_warning "无法自动检测显卡类型，请手动选择"
                gpu_choice="2"
                ;;
        esac
    fi
    
    if [[ "$gpu_choice" == "2" ]]; then
        install_gpu_flag=true
        echo ""
        echo "请选择显卡驱动："
        echo "1) NVIDIA (专有驱动)"
        echo "2) NVIDIA (开源驱动)"
        echo "3) AMD (开源驱动)"
        echo "4) Intel (集成显卡)"
        echo "5) VMware (虚拟机)"
        echo "6) VirtualBox (虚拟机)"
        echo "7) 跳过"
        read -rp "请输入选择 (1-7): " driver_type
        
        case $driver_type in
            1) gpu_driver="nvidia" ;;
            2) gpu_driver="nvidia-open" ;;
            3) gpu_driver="amd" ;;
            4) gpu_driver="intel" ;;
            5) gpu_driver="vmware" ;;
            6) gpu_driver="virtualbox" ;;
            7) 
                gpu_driver="none"
                install_gpu_flag=false
                ;;
            *)
                log_error "无效选择！"
                exit 1
                ;;
        esac
    fi
    
    if [[ "$gpu_choice" == "3" ]]; then
        gpu_driver="none"
        install_gpu_flag=false
    fi
    
    # 确认安装
    echo ""
    echo "=========================================="
    echo "安装配置摘要："
    echo "=========================================="
    echo "磁盘：$install_disk"
    echo "分区类型：$partition_type"
    echo "启动模式：$boot_mode"
    echo "主机名：$hostname"
    echo "用户名：$username"
    echo "网络连接：$( [[ "$use_wifi" == true ]] && echo "WiFi ($wifi_ssid)" || echo "有线" )"
    echo "镜像源：清华大学"
    echo "桌面环境：$desktop_environment"
    echo "显卡驱动：$gpu_driver"
    echo "=========================================="
    echo ""
    
    read -rp "确认开始安装吗？(y/N): " confirm
    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        log_warning "安装已取消"
        exit 0
    fi
    
    # 开始安装流程
    log_step "开始安装Arch Linux..."
    
    # 执行安装步骤
    if [[ "$partition_type" == "gpt" ]]; then
        partition_disk_gpt "$install_disk"
    else
        partition_disk_mbr "$install_disk"
    fi
    
    format_partitions
    mount_partitions
    install_base_system
    generate_fstab
    install_grub "$install_disk"
    chroot_configuration "$hostname" "$username" "$password"
    post_install_cleanup
    
    # 显示完成信息
    show_completion_message "$hostname"
}

# 执行主函数
main "$@"