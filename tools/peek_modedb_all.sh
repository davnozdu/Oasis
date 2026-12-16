P=/sys/module/onyxepd/parameters
rd() { echo "$1" > $P/peek; cat $P/ret | cut -d' ' -f1; }
echo "cur_idx(0x4489240)=$(rd 0x4489240)"
echo "fbmode-table(0x161ac90)=$(rd 0x161ac90) $(rd 0x161ac94) $(rd 0x161ac98) $(rd 0x161ac9c)"
i=0
while [ $i -lt 19 ]; do
  R=$((0x161ad20 + i*72))
  s5=$(rd $(printf '0x%x' $((R+0x1c))))
  s6=$(rd $(printf '0x%x' $((R+0x20))))
  s15=$(rd $(printf '0x%x' $((R+0x44))))
  line="rec$i ui0-14:"
  j=0
  while [ $j -le 14 ]; do
    line="$line $(rd $(printf '0x%x' $((R+8+4*j))))"
    j=$((j+1))
  done
  echo "$line | slot5=$s5 slot6=$s6 slot15=$s15"
  i=$((i+1))
done
