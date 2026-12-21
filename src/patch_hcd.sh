#!/usr/bin/env bash
set -euo pipefail
F="$1/drivers/usb/gadget/udc/dummy_hcd.c"
grep -q 'dummy_wake_lock' "$F" && exit 0
grep -qE '^static (const )?struct hc_driver dummy_hcd = \{' "$F" || { echo "::error::hc_driver dummy_hcd tidak ditemukan"; exit 1; }
sed -i -E '0,/^static (const )?struct hc_driver dummy_hcd = \{/s//static int dummy_wake_lock(struct usb_hcd *hcd, int is_lock) { return 0; }\nstatic int dummy_l2_check(struct usb_hcd *hcd) { return 0; }\n\n&\n\t.wake_lock = dummy_wake_lock,\n\t.usb_l2_check = dummy_l2_check,/' "$F"
grep -n -A4 'dummy_wake_lock' "$F"
