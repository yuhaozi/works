#!/bin/bash
# Run the existing 2.1 package with the new preflight and comparison in memory.
# No automatic installation. No modification of the package or router scripts.
set -uo pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd -P) || exit 1
self="$here/$(basename "$0")"
end(){
 local rc=$?
 trap - EXIT
 if [ -t 0 ];then read -r -p "按回车关闭窗口…" ignored || :;fi
 exit "$rc"
}
trap end EXIT
fail(){ echo "停止 · $*" >&2; exit 1; }
folder=${1:-}
if [ -z "$folder" ];then
 if [ -f "$here/mac.sh" ];then folder=$here
 elif [ -f "$HOME/Downloads/Paxora-ARM64-Trial-2.1-Mac/mac.sh" ];then folder="$HOME/Downloads/Paxora-ARM64-Trial-2.1-Mac"
 else
  folder=$(osascript -e 'POSIX path of (choose folder with prompt "请选择解压后的 Paxora-ARM64-Trial-2.1-Mac 文件夹")') || exit 1
 fi
fi
cd "$folder" || fail "无法进入所选目录。"
[ -f mac.sh ] && [ -f SHA256SUMS ] && [ -f Trial.command ] && [ -f mihomo35.gz ] || fail "请选择完整的 2.1 解压目录。"
shasum -a 256 -c SHA256SUMS >/dev/null 2>&1 || fail "原包校验失败，请重新解压。"
trial_source=$(perl -0777 - "$self" mac.sh <<'PATCH'
use strict;
use warnings;
my ($self,$base)=map {open my $fh,'<',$_ or die "read";scalar <$fh>} @ARGV;
my ($snippet)=$self=~/^# SAMPLE-BEGIN\n(.+?)^# SAMPLE-END$/ms;
my ($proxy)=$base=~/--proxy (http:\/\/[0-9.]+:7890) /;
die "version" unless defined($proxy) && defined($snippet) && $base=~/2\.1/ && $base=~/^stock35=/m && $base=~/^patch35=/m;
$base=~s/^sample\(\)\{.*?^counters\(\)\{/"trial_proxy=".$proxy."\n".$snippet."counters(){"/ems or die "sample";
$base=~s/^ sample [^\n]+\n before=[^\n]+\n if [^\n]*\n[^\n]+\n fi\n//m or die "baseline";
$base=~s/^ connect\n token=/ baseline || return 0\n connect\n token=/m or die "entry";
$base=~s/2\.1 · TUF/2.2 · TUF/g;
$base=~s/^ echo "[^\n]*robots\.txt。"/ echo "先经原代理检查三站，复现后才会要求 SSH 登录。"/m;
$base=~s/read -r -t 75 /read -r -t 50 /;
print $base;
PATCH
) || fail "无法匹配 2.1 启动脚本，未连接路由器。"
/bin/bash -n -c "$trial_source" || fail "本地语法检查未通过。"
/bin/bash -c "$trial_source" "$PWD/mac.sh" trial
exit "$?"
# SAMPLE-BEGIN
measure(){
 local j=$2 rc code via time tls msg metrics
 rm -f "$t/body"
 runs[$j]=$((runs[j]+1))
 rc=0
 metrics=$(curl -q --silent --proto '=https' --proxy "$trial_proxy" --noproxy '' --connect-timeout 6 --max-time 8 --max-filesize 524288 --output "$t/body" --write-out '%{http_code} %{http_connect} %{time_total} %{time_appconnect}' "${urls[$j]}") || rc=$?
 read -r code via time tls <<< "$metrics"
 if [ "$rc" = 0 ] && [ "$via" = 200 ] && [ "$code" = 200 ] && [ -s "$t/body" ] && grep -Eiq '^[[:space:]]*user-agent[[:space:]]*:' "$t/body";then
  score[$j]=$((score[j]+1)); msg="正文通过"
 elif [ "$rc" = 0 ];then msg="状态或正文不符"
 elif [ "$rc" = 60 ];then msg="证书未通过"
 elif [ "$via" != 200 ];then msg="代理隧道未建立"
 elif [ "$code" != 000 ];then msg="响应未完整接收"
 else
  case "$rc" in
   28|35|52|55|56)
     missed[$j]=$((missed[j]+1))
     case "$tls" in 0|0.000000) msg="隧道已建立，TLS 未完成";; *) msg="TLS 后未收到 HTTP 状态";;esac
     [ "$rc" != 28 ] || msg="$msg，超时" ;;
   *) msg="其他传输错误" ;;
  esac
 fi
 echo "$1 ${runs[$j]} · ${sites[$j]} · $msg · curl=$rc CONNECT=${via:-?} HTTP=${code:-?} ${time:-?}s"
}
sample(){
 local j i
 score=(0 0 0); runs=(0 0 0); missed=(0 0 0)
 for j in 0 1 2 2 1 0;do measure "$1" "$j";done
 if [ "$1" = 原版 ];then
  p22_target=-1; local highest=0
  for j in 0 1 2;do
   if [ "${missed[$j]}" -gt "$highest" ];then p22_target=$j; highest=${missed[$j]};fi
  done
 fi
 if [ "$p22_target" -ge 0 ];then
  echo "${sites[$p22_target]} · 追加四次独立连接，间隔两秒。"
  for i in 1 2 3 4;do sleep 2;measure "$1" "$p22_target";done
 fi
}
baseline(){
 echo "2.2 · 原版两轮，必要时追加四次。只检查公开文件。"
 sample 原版
 before=("${score[@]}")
 if [ "$p22_target" -lt 0 ];then
  echo "三站均未复现符合条件的隧道内连接故障，未启停代理。"
  return 1
 fi
 echo "${sites[$p22_target]} · 正文通过 ${before[$p22_target]}/6 · 隧道内连接失败 ${missed[$p22_target]}/6"
 if [ "${missed[$p22_target]}" -lt 2 ];then
  echo "仅复现一次连接失败，保留原版。"
  return 1
 fi
 echo "重复失败已复现，允许进入试用确认。"
 return 0
}
compare(){
 local i
 better=0; worse=0
 for i in 0 1 2;do
  echo "${sites[$i]} · ${before[$i]}/${runs[$i]} → ${score[$i]}/${runs[$i]}"
  if [ "${before[$i]}" -gt "${score[$i]}" ];then worse=1;fi
 done
 if [ "${score[$p22_target]}" -eq 6 ] && [ "${before[$p22_target]}" -le 4 ];then better=1;fi
}
# SAMPLE-END
