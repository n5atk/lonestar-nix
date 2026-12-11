# Everyday desktop.
enabled INSTALL_DAILY && apt_install_list "$KIT_DIR/packages/daily.list"
enabled INSTALL_CONKY && apt_install_list "$KIT_DIR/packages/conky.list"
true
