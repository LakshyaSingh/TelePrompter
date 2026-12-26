#!/bin/sh
# Bundles film.js. Needs, in this folder: npm i three@0.188.0 esbuild@0.28.2
cd "$(dirname "$0")" && ./node_modules/.bin/esbuild film.js --bundle --format=esm --minify --target=es2022 --outfile=film.built.js --log-level=warning
