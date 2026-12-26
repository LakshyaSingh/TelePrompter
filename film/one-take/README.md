# One take

A film with no voice-over: the viewer reads it out loud. 51 seconds, one continuous shot, 60 frames a second.

- `script.js` every word and the beat it is spoken on
- `film.js` the picture, a pure function of time. Each frame averages 32 to 160 exact moments and lens positions, so the motion blur and focus are real
- `sound.mjs` the song cut to the film, plus three quiet sounds (the drop, the lens closing, going into the lens), generated in code
- `build.sh out.mp4 [height] [samples] [workers]` renders it. Run `npm i three@0.188.0 esbuild@0.28.2` and `./pack.sh` first

The Mac, its desktop and the app window are drawn, not recorded. Controls and scrolling follow the real app.

## Music

"Horizons" by JMHBM (Beat Mekanik), https://freemusicarchive.org/music/beat-mekanik/single/horizons-1/, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), edited: shortened, rearranged, slowed to a stop once, faded. Include this credit wherever the film is posted. The song is not covered by this project's MIT license.
