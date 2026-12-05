#!/bin/bash

# ================= 配置区域 =================
TARGET_PATHS=(
    "/Data/Public_Root/test.com/public_html" 
    "/etc/passwd" 
    "/etc/shadow" 
    "/etc/group" 
    "/etc/sudoers" 
    "/etc/ssh/sshd_config" 
    "/etc/crontab"
    "/var/spool/cron"
)

EXCLUDE_LIST=(
    "/Data/Public_Root/test.com/public_html/writable" 
    "/Data/Public_Root/test.com/public_html/public/uploads"
)

DB_DIR="/var/log/integrity_db"
CURRENT_DB="$DB_DIR/current_md5.txt"
PREV_DB="$DB_DIR/prev_md5.txt"

TG_BOT_TOKEN="你的Telegram_Bot_Token"
TG_CHAT_ID="你的Telegram_Chat_ID"

# 变动文件很多时，单条 Telegram 消息最多展示多少条路径
MAX_SHOW_FILES=30
# ============================================

mkdir -p "$DB_DIR"
[ -f "$CURRENT_DB" ] && cp "$CURRENT_DB" "$PREV_DB"

# 动态构建 find 的排除参数
FIND_EXCLUDE_ARGS=()
for exclude in "${EXCLUDE_LIST[@]}"; do
    FIND_EXCLUDE_ARGS+=( -path "$exclude" -prune -o )
done

# 生成当前 MD5 数据库
> "$CURRENT_DB"
for path in "${TARGET_PATHS[@]}"; do
    if [ -d "$path" ]; then
        find "$path" "${FIND_EXCLUDE_ARGS[@]}" -type f -print0 2>/dev/null | xargs -0 -P 4 md5sum >> "$CURRENT_DB"
    elif [ -f "$path" ]; then
        md5sum "$path" >> "$CURRENT_DB"
    fi
done

# 按文件路径（第2列）稳定排序，减少遍历顺序差异带来的干扰
sort -k 2,2 -o "$CURRENT_DB" "$CURRENT_DB"

# 首次运行初始化
if [ ! -f "$PREV_DB" ]; then
    echo "初始化完成：已成功建立基准 MD5 数据库。"
    exit 0
fi

# 对比新旧 MD5 指纹，仅提取去重后的变动文件路径（去掉 MD5 值）
CHANGED_LIST=$(diff "$PREV_DB" "$CURRENT_DB" 2>/dev/null \
    | grep '^[<>]' \
    | sed -E 's/^[<>][[:space:]]+[0-9a-fA-F]{32}[[:space:]]+\*?//' \
    | sort -u)

if [ -n "$CHANGED_LIST" ]; then
    TOTAL_COUNT=$(echo "$CHANGED_LIST" | grep -c .)
    DISPLAY_FILES=$(echo "$CHANGED_LIST" | head -n "$MAX_SHOW_FILES")

    MSG="⚠️ 【安全警告】检测到文件发生变动！
变动文件总数：${TOTAL_COUNT} 个

变动文件清单：
${DISPLAY_FILES}"

    if [ "$TOTAL_COUNT" -gt "$MAX_SHOW_FILES" ]; then
        MSG="${MSG}
... 还有 $((TOTAL_COUNT - MAX_SHOW_FILES)) 个文件未列出"
    fi

    if [ "${#MSG}" -gt 3900 ]; then
        MSG="${MSG:0:3850}
... 消息过长已截断"
    fi

    curl -s -X POST "https://api.telegram.org/bot${TG_BOT_TOKEN}/sendMessage" \
        --data-urlencode "chat_id=${TG_CHAT_ID}" \
        --data-urlencode "text=${MSG}" > /dev/null
else
	:
    # 【测试阶段保留】确认 Telegram 通道与巡检正常；正式投产时可将下面 4 行加上 # 注释掉
    #	不要注释掉上方的冒号，因为注释掉下面4 行后，else与fi中间必须要有一条命令，不然脚本会报错
	MSG="✅ 【安全巡检】监控文件无变动，系统运行正常。"
    curl -s -X POST "https://api.telegram.org/bot${TG_BOT_TOKEN}/sendMessage" \
        --data-urlencode "chat_id=${TG_CHAT_ID}" \
        --data-urlencode "text=${MSG}" > /dev/null
fi