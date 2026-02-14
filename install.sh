#!/bin/bash

# 定义日志文件路径
LOG_FILE="arch_install.log"

# 将输出重定向到日志文件
exec > >(tee -a "$LOG_FILE") 2>&1

# 检测磁盘操作系统
detect_os() {
    echo "Detecting other operating systems..."
    os_prober_output=$(os-prober)
    if [ -n "$os_prober_output" ]; then
        echo "Other operating systems detected:"
        echo "$os_prober_output"
        read -p "Do you want to keep them and add to grub menu? (y/n): " keep_os
        if [ "$keep_os" != "y" ]; then
            echo "Other operating systems will not be added to grub menu."
        fi
    else
        echo "No other operating systems detected."
    fi
}

# 配置清华源
configure_tuna_mirror() {
    echo "Configuring Tuna mirror..."
    echo "Server = https://mirrors.tuna.tsinghua.edu.cn/archlinux/\$repo/os/\$arch" > /etc/pacman.d/mirrorlist
}

# 安装基本系统
install_base_system() {
    echo "Installing base system..."
    pacstrap /mnt base linux linux-firmware vim
}

# 安装图形界面
install_desktop_environment() {
    echo "Installing desktop environment..."
    echo "Available desktop environments:"
    echo "1. GNOME"
    echo "2. KDE Plasma"
    echo "3. XFCE"
    echo "4. LXDE"
    read -p "Please choose a desktop environment (1-4): " desktop_choice

    case $desktop_choice in
        1)
            pacstrap /mnt gnome
            ;;
        2)
            pacstrap /mnt plasma-desktop
            ;;
        3)
            pacstrap /mnt xfce4
            ;;
        4)
            pacstrap /mnt lxde
            ;;
        *)
            echo "Invalid choice. Defaulting to GNOME."
            pacstrap /mnt gnome
            ;;
    esac
}

# 安装GRUB
install_grub() {
    echo "Installing GRUB..."
    grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=ArchLinux
    grub-mkconfig -o /boot/grub/grub.cfg
}

# 安装显卡驱动
install_graphics_driver() {
    echo "Installing graphics driver..."
    pacman -S --noconfirm nvidia
}

# 分区和格式化
partition_and_format() {
    echo "Partitioning and formatting the disk..."
    read -p "Enter the disk to partition (e.g., /dev/sda): " disk
    read -p "Choose partition scheme (1. GPT, 2. MBR): " partition_scheme

    case $partition_scheme in
        1)
            parted $disk mklabel gpt
            ;;
        2)
            parted $disk mklabel msdos
            ;;
        *)
            echo "Invalid choice. Defaulting to GPT."
            parted $disk mklabel gpt
            ;;
    esac

    parted $disk mkpart primary 1MiB 512MiB
    parted $disk mkpart primary 512MiB 100%
    mkfs.fat -F32 ${disk}1
    mkfs.ext4 ${disk}2
    mount ${disk}2 /mnt
    mkdir /mnt/boot
    mount ${disk}1 /mnt/boot
}

# 主函数
main() {
    detect_os
    configure_tuna_mirror
    partition_and_format
    install_base_system
    install_desktop_environment
    install_grub
    install_graphics_driver
    echo "Installation completed. Please reboot your system."
}

# 执行主函数
main
