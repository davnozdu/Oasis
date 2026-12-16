P=/sys/module/onyxepd/parameters
i=0
while [ $i -lt 144 ]; do
  off=$(printf '0x%x' $((0x161ad20 + i)))
  echo "$off" > $P/peek
  v=$(cat $P/ret | cut -d' ' -f1)
  echo "$off $v"
  i=$((i+4))
done
