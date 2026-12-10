#!/bin/zsh
# Controlla che il codice compili (UIKit via Mac Catalyst), anche senza Xcode installato.
# Uso: ./check.sh            -> tutti i file
#      ./check.sh file1 ...  -> solo i file indicati (più quelli in App/Core)
set -e
cd "${0:A:h}"
S=$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk 2>/dev/null | tail -1)
[[ -d /Applications/Xcode.app ]] && S=$(xcrun --sdk macosx --show-sdk-path)
if (( $# )); then
  files=(Tratto.swiftpm/App/Core/**/*.swift "$@")
else
  files=(Tratto.swiftpm/App/**/*.swift)
fi
swiftc -typecheck -swift-version 5 -target arm64-apple-ios16.0-macabi -sdk "$S" \
  -Fsystem "$S/System/iOSSupport/System/Library/Frameworks" \
  -I "$S/System/iOSSupport/usr/lib/swift" -L "$S/System/iOSSupport/usr/lib/swift" \
  -module-name AppModule ${(u)files}
echo "OK: ${#files} file"
