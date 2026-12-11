# fldigi suite, WSJT-X, JS8Call, Hamlib.
enabled INSTALL_DIGITAL || return 0
apt_install_list "$KIT_DIR/packages/ham-digital.list"
for b in fldigi wsjtx js8call flrig rigctld; do
  command -v "$b" >/dev/null && ok "$b present" || warn "$b missing after install"
done
true
