// Everything the film says, and the beat each word is spoken on. The viewer is the narrator.
export const BPM = 123, BEATS = 104, FREEZE = [33.9, 40];
const say = (s, ...t) => s.split(' ').map((w, i) => ({ w, t: t[i] }));
// inside the app
export const APP = [say('This film has no voice-over.', 1, 1.5, 2, 2.5, 3), say('That part is yours.', 5.5, 6, 6.5, 7), say('So read this out loud.', 9, 9.5, 10, 10.5, 11), say('Your voice moves the script.', 16, 17, 18, 18.5, 19), say('Slow down, it slows down.', 20.5, 21.25, 22.5, 23.25, 24.25)];
// flying along the line
export const LINE = [...say('Your voice moves the script.', 16, 17, 18, 18.5, 19), ...say('Slow down, it slows down.', 20.5, 21.25, 22.5, 23.25, 24.25), ...say('Talk faster and it keeps right up with you.', 26, 26.5, 27.5, 28, 28.5, 29, 29.5, 30, 30.5), ...say('Then stop.', 32, 33)];
export const WAITS = say('It waits.', 36.5, 37.25);
// all around you
export const WALL = { A: say('Skip ahead,', 41.5, 42), B: say('and it skips with you.', 44, 44.5, 45, 45.5, 46), C: say('Lose your place,', 48, 48.5, 49), D: say('and it finds you.', 52.5, 53, 53.5, 54) };
// under the camera
export const ISLE = [say('It opens right under your camera,', 65, 65.5, 66, 66.5, 67, 67.5), say('so your eyes stay on them.', 69, 69.5, 70, 70.5, 71, 71.5), say('And when you share your screen,', 73, 73.5, 74, 74.5, 75, 75.5), say('they never see it.', 78, 78.5, 79, 80)];
export const FILL = 'Good morning, everyone, and thank you for being here. Today I want to show you something we made for teachers. It started with one question. What if class notes wrote themselves? We asked forty teachers how they spend a Sunday evening. Most of them said the same thing. They were typing up a lesson they had already given. So we built a small tool that listens, writes, and then gets out of the way. Nothing to set up and nothing to learn. You open it, you teach, and the notes are there when you finish. We have three goals this spring. First, make it simple. Then, make it fast. And keep it free for every classroom that wants it. Let me tell you about a school we visited in October. The bell rang, the room emptied, and the board was still full. A student stayed behind to copy it down by hand. That was the moment we knew what this had to be. Questions are welcome at any point.'.split(' ');
