#!/bin/bash
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
unzip -q Trial22.zip -d "$tmp"
cmp Trial22.command "$tmp/Trial22.command"
test -x "$tmp/Trial22.command"
echo "Archive and executable permission verified"
/bin/bash -n "$tmp/Trial22.command"
cd "$tmp"
touch Trial.command mihomo35.gz
cat > mac.sh <<'BASE'
#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")" || exit 1
stock35=dummy
patch35=dummy
t=.
sites=(Alpha Beta Gamma)
urls=(https://alpha.invalid/ https://beta.invalid/ https://gamma.invalid/)
sleep(){ :; }
connect(){ echo eligible; }
curl(){
 local idx
 idx=$(cat n)
 echo $((idx+1)) > n
 # Model initial two rounds A B C C B A and four repeats on A.
 case "$CASE:$idx" in
  netflix:1|netflix:7|disney:2|disney:3|mixed:0|mixed:1|mixed:4) echo "000 200 8.0 0.000000";return 28;;
  cert:0|cert:5) echo "000 200 0.10 0.000000";return 60;;
  badproxy:0|badproxy:5) echo "000 000 0.1 0.000000";return 7;;
  denied:0|denied:5) echo "403 200 0.10 0.08";return 0;;
  once:0|repeat:0|repeat:6|regress:0|regress:6|after:0|after:5|after:19|regress:11)
    echo "000 200 5.012 0.000000";return 35;;
 esac
 echo 'User-agent: *' > body
 echo "200 200 0.15 0.12"
}
sample(){
 curl --proxy http://127.0.0.1:7890 --silent
}
compare(){ :; }
counters(){
 :
}
main(){
 echo "Trial 2.1"
 connect
 token=demo
 sample BEFORE
 before=("${score[@]}")
 if [ 1 = 1 ];then
   echo old;return 0
 fi
 sample AFTER
 compare
 echo "outcome $better $worse"
}
main
BASE
shasum -a 256 mac.sh >SHA256SUMS
for CASE in once repeat after regress cert denied badproxy normal netflix disney mixed;do
 export CASE
 echo 0 >n
 /bin/bash ./Trial22.command . >log
 case "$CASE" in
  once) test "$(cat n)" -eq 10; ! grep -q eligible log || exit 1; grep -q 'curl=35 CONNECT=200 HTTP=000' log ;;
  netflix|disney|mixed) test "$(cat n)" -eq 20; grep -q "outcome 1 0" log; if [ "$CASE" = disney ]; then grep -q "Gamma .* 4/6" log; else grep -q "Beta .* 4/6" log;fi ;;
  repeat) test "$(cat n)" -eq 20; grep -q 'outcome 1 0' log ;;
  after) grep -q 'outcome 0 0' log ;;
  regress) grep -q 'outcome 1 1' log ;;
  *) test "$(cat n)" -eq 6; ! grep -q eligible log || exit 1 ;;
 esac
 echo "$CASE PASS"
done
echo changed >>mac.sh
if /bin/bash ./Trial22.command . >log 2>&1;then exit 1;fi
echo "integrity gate PASS"
