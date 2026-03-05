#!/data/data/com.termux/files/usr/bin/bash

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

DEST="/storage/emulated/0/Download"
LAST_FPATH=""

banner() {
  clear
  echo -e "${CYAN}${BOLD}"
  echo "  ╔════════════════════════════════════════╗"
  echo "  ║   🔽  MediaFire Installer              ║"
  echo "  ╚════════════════════════════════════════╝"
  echo -e "${NC}"
}

check_deps() {
  for dep in curl wget python; do
    command -v "$dep" &>/dev/null || pkg install -y "$dep" &>/dev/null
  done
  [ ! -d "$DEST" ] && termux-setup-storage && sleep 2
  mkdir -p "$DEST"
}

fetch_mediafire() {
  local url="$1"
  local PAGE
  PAGE=$(curl -s -L \
    -H "User-Agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120.0.0.0 Safari/537.36" \
    -H "Accept: text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8" \
    -H "Referer: https://www.mediafire.com/" \
    "$url")

  python -c "
import sys, re
html = sys.stdin.read()
url_arg = sys.argv[1] if len(sys.argv) > 1 else ''

candidates = []
for p in [
  r'\"(https?://download\d*\.mediafire\.com/[^\"]+)\"',
  r\"'(https?://download\d*\\.mediafire\\.com/[^']+)'\",
  r'(https?://download\d+\.mediafire\.com/[^\s\"<>\']+)',
  r'window\.location\.href\s*=\s*[\"\'](https?://[^\"\']+)[\"\']\s*;',
  r'\"direct_download_url\":\s*\"([^\"]+)\"',
]:
  for m in re.finditer(p, html):
    lnk = m.group(1)
    if 'mediafire' in lnk or 'download' in lnk.lower():
      candidates.append(lnk)

link = max(candidates, key=len) if candidates else ''

name = ''
m = re.search(r'/([^/]+\.(apk|zip|rar|exe))', url_arg, re.IGNORECASE)
if m:
  name = m.group(1)
if not name:
  for p in [
    r'og:title[^>]+content=[\"\'](.*?)[\"\']',
    r'class=[\"\']+filename[\"\']+[^>]*>([^<]+)<',
  ]:
    m = re.search(p, html)
    if m:
      name = m.group(1).strip().replace(' | MediaFire','').replace(' - MediaFire','').strip()
      if name and name != 'MediaFire': break
if not name:
  name = 'file_mediafire.apk'
if '.' not in name.split('/')[-1]:
  name += '.apk'

print(f'OK|{name}|{link}') if link else print('ERROR|Direct link tidak ditemukan')
" "$url" <<< "$PAGE" 2>/dev/null
}

download_file() {
  local name="$1"
  local link="$2"
  local filepath="$DEST/$name"
  LAST_FPATH=""

  echo -e "\n${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  echo -e "  📥 ${BOLD}$name${NC}"
  echo ""

  wget --show-progress -q \
    --user-agent="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36" \
    -O "$filepath" "$link"

  if [ $? -eq 0 ] && [ -s "$filepath" ]; then
    SIZE=$(du -h "$filepath" | cut -f1)
    echo -e "\n  ${GREEN}[✓] Download selesai — $SIZE${NC}"
    LAST_FPATH="$filepath"
    return 0
  else
    echo -e "  ${RED}[✗] Download gagal!${NC}"
    rm -f "$filepath"
    return 1
  fi
}

install_apk() {
  local filepath="$1"
  [ -z "$filepath" ] || [ ! -f "$filepath" ] && \
    echo -e "  ${RED}[✗] File tidak ada${NC}" && return 1

  local name=$(basename "$filepath")
  echo -e "  📲 Install ${BOLD}$name${NC} ..."

  INSTALL_OUT=$(su -c "pm install -r '$filepath'" 2>&1)

  if echo "$INSTALL_OUT" | grep -qi "success"; then
    echo -e "  ${GREEN}[✓] Berhasil diinstall${NC}"
    return 0
  fi

  # Coba downgrade flag
  INSTALL_OUT=$(su -c "pm install -r -d '$filepath'" 2>&1)
  if echo "$INSTALL_OUT" | grep -qi "success"; then
    echo -e "  ${GREEN}[✓] Berhasil diinstall${NC}"
    return 0
  fi

  echo -e "  ${RED}[✗] Install gagal: $(echo $INSTALL_OUT | tail -1)${NC}"
  return 1
}

input_links() {
  declare -ga URL_LIST=()
  echo -e "${BOLD}Masukkan link MediaFire (Enter kosong / 'done' jika selesai):${NC}"
  echo ""
  local i=1
  while true; do
    read -p "🔗 #$i: " url
    if [ "$url" = "done" ] || [ -z "$url" ]; then
      [ ${#URL_LIST[@]} -eq 0 ] && echo -e "${RED}Minimal 1 link!${NC}" && continue
      break
    elif ! echo "$url" | grep -q "mediafire.com"; then
      echo -e "${RED}  Bukan link MediaFire, skip${NC}"
      continue
    else
      URL_LIST+=("$url")
      echo -e "${GREEN}  ✓ Ditambahkan${NC}"
      i=$((i+1))
    fi
  done
  echo ""
}

main() {
  banner
  check_deps
  input_links

  local TOTAL=${#URL_LIST[@]}
  local SUCCESS=0
  local FAIL=0
  declare -a INSTALL_STATUS=()

  # ── Download semua dulu ──
  echo -e "${BOLD}📥 Download ($TOTAL file)...${NC}"

  declare -a DL_PATHS=()
  declare -a DL_NAMES=()

  for i in "${!URL_LIST[@]}"; do
    local url="${URL_LIST[$i]}"
    local num=$((i+1))

    echo -e "\n  [${num}/${TOTAL}] Fetching..."
    RESULT=$(fetch_mediafire "$url")
    STATUS=$(echo "$RESULT" | cut -d'|' -f1)

    if [ "$STATUS" = "ERROR" ]; then
      MSG=$(echo "$RESULT" | cut -d'|' -f2)
      echo -e "  ${RED}[✗] $MSG${NC}"
      DL_PATHS+=("")
      DL_NAMES+=("unknown")
      FAIL=$((FAIL+1))
      continue
    fi

    NAME=$(echo "$RESULT" | cut -d'|' -f2)
    LINK=$(echo "$RESULT" | cut -d'|' -f3)
    DL_NAMES+=("$NAME")

    download_file "$NAME" "$LINK"
    if [ $? -eq 0 ]; then
      DL_PATHS+=("$LAST_FPATH")
    else
      DL_PATHS+=("")
      FAIL=$((FAIL+1))
    fi
  done

  # ── Install semua ──
  echo ""
  echo -e "${BOLD}📲 Install ($TOTAL file)...${NC}"
  echo ""

  for i in "${!DL_PATHS[@]}"; do
    local fp="${DL_PATHS[$i]}"
    local num=$((i+1))
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    if [ -z "$fp" ]; then
      echo -e "  [${num}] ${RED}[✗] Dilewati (download gagal)${NC}"
      INSTALL_STATUS+=("GAGAL")
      continue
    fi
    install_apk "$fp"
    if [ $? -eq 0 ]; then
      SUCCESS=$((SUCCESS+1))
      INSTALL_STATUS+=("OK")
    else
      FAIL=$((FAIL+1))
      INSTALL_STATUS+=("GAGAL")
    fi
  done

  # ── Ringkasan ──
  echo ""
  echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  echo -e "${BOLD}  📊 Ringkasan Install:${NC}"
  echo ""
  for i in "${!DL_NAMES[@]}"; do
    if [ "${INSTALL_STATUS[$i]}" = "OK" ]; then
      echo -e "  ${GREEN}[✓]${NC} ${DL_NAMES[$i]}"
    else
      echo -e "  ${RED}[✗]${NC} ${DL_NAMES[$i]}"
    fi
  done
  echo ""
  echo -e "  ${GREEN}Berhasil: $SUCCESS${NC}  ${RED}Gagal: $FAIL${NC}"
  echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
}

main "$@"
