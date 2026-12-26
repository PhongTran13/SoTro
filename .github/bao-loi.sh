#!/bin/bash
# Chạy một lệnh, lưu nhật ký và đưa lỗi lên trang lượt chạy. Dùng: bao-loi.sh <tệp log> <lệnh...>
log=$1; shift
"$@" > "$log" 2>&1
code=$?
grep -E '\*\* |Executed [0-9]+ test' "$log" | sort -u
if [ $code -ne 0 ]; then
  errors=$(grep -E 'error:|failed -|Fatal error' "$log" | sed "s|$PWD/||g" | sort -u | head -40)
  [ -z "$errors" ] && errors=$(tail -30 "$log")
  echo "$errors"
  text=${errors//'%'/'%25'}; text=${text//$'\n'/'%0A'}
  echo "::error title=Xcode::$text"
fi
exit $code
