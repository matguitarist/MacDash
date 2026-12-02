#!/usr/bin/env bash
# Every word a person reads has French, on the Mac and on the phone.
# Prints "L10N PASS", or lists what's missing and exits 1.
#
# Mac: every string the agent's code shows (Text, Button, Toggle, Picker, Label,
#      .help, String(localized:)) is a key of agent/Localization/Localizable.xcstrings
#      with a translated French value.
# Phone: values-fr/strings.xml has the same names as values/strings.xml, and no
#      composable passes English straight to Text, Tile or Placeholder.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
exec python3 -I "$root/tools/l10n_check.py" "$root"
