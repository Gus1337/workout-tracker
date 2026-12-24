// Generates the PWA, home-screen and iOS app icons from one SVG. Run: node scripts/make-icons.mjs
import sharp from "sharp";
import { writeFile } from "node:fs/promises";

// A dumbbell mark on Prussian. `pad` shrinks the mark into the maskable safe zone.
const svg = (pad = 0, rounded = true) => `
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512">
  <rect width="512" height="512" rx="${rounded ? 112 : 0}" fill="#1B263B"/>
  <g transform="translate(256 256) scale(${1 - pad}) translate(-256 -256)" fill="#F3F3F0">
    <rect x="96" y="176" width="44" height="160" rx="14"/>
    <rect x="148" y="146" width="48" height="220" rx="16"/>
    <rect x="196" y="238" width="120" height="36" rx="10"/>
    <rect x="316" y="146" width="48" height="220" rx="16"/>
    <rect x="372" y="176" width="44" height="160" rx="14"/>
  </g>
</svg>`;

const out = [
  ["public/icons/icon-192.png", 192, svg()],
  ["public/icons/icon-512.png", 512, svg()],
  ["public/icons/maskable-512.png", 512, svg(0.25, false)],
  // iOS applies its own corner mask, so the apple icon is square.
  ["public/icons/apple-touch-icon.png", 180, svg(0.08, false)],
  ["src/app/icon.png", 64, svg()],
  ["ios/Workout/Assets.xcassets/AppIcon.appiconset/icon.png", 1024, svg(0.08, false)],
];
for (const [file, size, src] of out) {
  await writeFile(file, await sharp(Buffer.from(src)).resize(size, size).png().toBuffer());
  console.log("wrote", file);
}
