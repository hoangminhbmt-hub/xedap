#!/bin/bash
# Gộp mã phần "Học đường trước" thành android/app/src/main/assets/hocban/app.js.
# Chạy tay sau khi sửa src/ (GitHub Actions không chạy bước này): npm install, rồi bash build-web.sh
set -e; cd "$(dirname "$0")"; O=../android/app/src/main/assets/hocban/app.js
node node_modules/esbuild/bin/esbuild src/main.js --bundle --minify --target=chrome80 --outfile=$O --log-level=warning
sed -i 's/Object\.hasOwn(/Object.prototype.hasOwnProperty.call(/g' $O # chạy được trên nhân web cũ
