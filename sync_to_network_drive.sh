#!/bin/bash
# 同步博客文件到网络驱动器
# Sync blog files to network drive

set -euo pipefail

# ---- 配置 / Configuration ----
NETWORK_DRIVE="${NETWORK_DRIVE:-}"        # 网络驱动器路径, e.g. //192.168.1.100/share or nfs-server:/export
MOUNT_POINT="${MOUNT_POINT:-/mnt/network_drive}"
DRIVE_TYPE="${DRIVE_TYPE:-cifs}"          # cifs (SMB/Windows share) or nfs
MOUNT_OPTIONS="${MOUNT_OPTIONS:-}"        # 额外挂载选项 / extra mount options
SOURCE_DIR="${SOURCE_DIR:-$(dirname "$(realpath "$0")")}"
DEST_SUBDIR="${DEST_SUBDIR:-blog}"        # 目标子目录 / destination subdirectory on the network drive
RSYNC_OPTS="${RSYNC_OPTS:--avz --delete --exclude='.git/'}"

# ---- 帮助信息 / Usage ----
usage() {
    cat <<EOF
用法 / Usage: $(basename "$0") [options]

同步博客文件到网络驱动器。
Sync blog files to a network drive.

环境变量 / Environment variables:
  NETWORK_DRIVE    网络驱动器地址 (必须)
                   Network drive address (required)
                   SMB 示例: //192.168.1.100/share
                   NFS 示例: 192.168.1.100:/export/share
  MOUNT_POINT      本地挂载点 (默认: /mnt/network_drive)
                   Local mount point (default: /mnt/network_drive)
  DRIVE_TYPE       驱动器类型: cifs 或 nfs (默认: cifs)
                   Drive type: cifs or nfs (default: cifs)
  MOUNT_OPTIONS    额外挂载选项 / Extra mount options
                   SMB 示例: username=user,password=pass,uid=\$(id -u),gid=\$(id -g)
                   NFS 示例: ro,noatime
  SOURCE_DIR       源目录 (默认: 脚本所在目录)
                   Source directory (default: script directory)
  DEST_SUBDIR      目标子目录名 (默认: blog)
                   Destination subdirectory name (default: blog)
  RSYNC_OPTS       rsync 选项 (默认: -avz --delete --exclude='.git/')
                   rsync options (default: -avz --delete --exclude='.git/')

选项 / Options:
  -h, --help       显示此帮助信息 / Show this help message
  --dry-run        模拟运行，不实际同步 / Dry run, do not actually sync
  --no-mount       跳过挂载步骤（驱动器已挂载）/ Skip mount step (drive already mounted)

示例 / Examples:
  # SMB/CIFS 共享
  NETWORK_DRIVE="//192.168.1.100/share" \\
  MOUNT_OPTIONS="username=myuser,password=mypass" \\
  $(basename "$0")

  # NFS 共享
  NETWORK_DRIVE="192.168.1.100:/export/share" \\
  DRIVE_TYPE="nfs" \\
  $(basename "$0")

  # 驱动器已挂载时
  MOUNT_POINT="/mnt/myblog" \\
  $(basename "$0") --no-mount
EOF
}

# ---- 参数解析 / Argument parsing ----
DRY_RUN=false
NO_MOUNT=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        --dry-run)
            DRY_RUN=true
            RSYNC_OPTS="$RSYNC_OPTS --dry-run"
            shift
            ;;
        --no-mount)
            NO_MOUNT=true
            shift
            ;;
        *)
            echo "未知选项 / Unknown option: $1" >&2
            usage
            exit 1
            ;;
    esac
done

# ---- 依赖检查 / Dependency check ----
check_deps() {
    local missing=()
    command -v rsync >/dev/null 2>&1 || missing+=("rsync")
    if [[ "$NO_MOUNT" == false ]]; then
        command -v mount >/dev/null 2>&1 || missing+=("mount")
        if [[ "$DRIVE_TYPE" == "cifs" ]]; then
            command -v mount.cifs >/dev/null 2>&1 || missing+=("cifs-utils (mount.cifs)")
        fi
    fi
    if [[ ${#missing[@]} -gt 0 ]]; then
        echo "错误: 缺少依赖 / Error: missing dependencies: ${missing[*]}" >&2
        echo "请安装 / Please install: sudo apt-get install rsync cifs-utils" >&2
        exit 1
    fi
}

# ---- 挂载网络驱动器 / Mount network drive ----
mount_drive() {
    if [[ -z "$NETWORK_DRIVE" ]]; then
        echo "错误: 未设置 NETWORK_DRIVE / Error: NETWORK_DRIVE is not set" >&2
        echo "请设置环境变量或查看帮助 / Please set the environment variable or see --help" >&2
        exit 1
    fi

    if mountpoint -q "$MOUNT_POINT" 2>/dev/null; then
        echo "网络驱动器已挂载 / Network drive already mounted at $MOUNT_POINT"
        return 0
    fi

    echo "创建挂载点 / Creating mount point: $MOUNT_POINT"
    sudo mkdir -p "$MOUNT_POINT"

    local opts=()
    if [[ -n "$MOUNT_OPTIONS" ]]; then
        opts+=("-o" "$MOUNT_OPTIONS")
    fi

    echo "挂载 $NETWORK_DRIVE 到 $MOUNT_POINT (类型: $DRIVE_TYPE)"
    echo "Mounting $NETWORK_DRIVE to $MOUNT_POINT (type: $DRIVE_TYPE)"
    sudo mount -t "$DRIVE_TYPE" "${opts[@]}" "$NETWORK_DRIVE" "$MOUNT_POINT"
    echo "挂载成功 / Mount successful"
}

# ---- 卸载网络驱动器 / Unmount network drive ----
unmount_drive() {
    if mountpoint -q "$MOUNT_POINT" 2>/dev/null; then
        echo "卸载网络驱动器 / Unmounting network drive..."
        sudo umount "$MOUNT_POINT" && echo "卸载成功 / Unmount successful"
    fi
}

# ---- 同步文件 / Sync files ----
sync_files() {
    local dest="$MOUNT_POINT/$DEST_SUBDIR"

    if [[ "$DRY_RUN" == true ]]; then
        echo "=== 模拟运行模式 / DRY RUN MODE ==="
    fi

    echo "源目录 / Source:      $SOURCE_DIR"
    echo "目标目录 / Destination: $dest"
    echo "rsync 选项 / Options:   $RSYNC_OPTS"
    echo ""

    # shellcheck disable=SC2086
    rsync $RSYNC_OPTS "$SOURCE_DIR/" "$dest/"

    if [[ "$DRY_RUN" == false ]]; then
        echo ""
        echo "同步完成 / Sync completed successfully!"
    else
        echo ""
        echo "模拟运行完成 / Dry run completed."
    fi
}

# ---- 主流程 / Main ----
main() {
    check_deps

    if [[ "$NO_MOUNT" == false ]]; then
        mount_drive
        trap 'unmount_drive' EXIT
    fi

    sync_files
}

main "$@"
