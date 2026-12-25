/**
 * The moving banner at the top of the README, and the download button under it:
 *
 *   node Scripts/readme-banner.mjs            writes .github/assets/banner.webp and download.png
 *   node Scripts/readme-banner.mjs --still    one PNG of the first frame, to look at while designing
 *
 * The layout is Words EX's banner (`tools/readme-banner.ts` there), so the two read as a pair. What
 * tells them apart: Words EX is a dark player card, Words is a light flashcard with Wordy beside it.
 * The card behaves as it does in the app: the word alone, then its article, a rule and the meaning.
 *
 * Needs Playwright with Chromium. This project has no node_modules of its own, so it is borrowed from
 * a Words EX checkout beside this one; PLAYWRIGHT_FROM names another folder that has it.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const ASSETS = join(ROOT, ".github/assets");
const from = process.env.PLAYWRIGHT_FROM ?? join(ROOT, "../Words EX");
const { chromium } = createRequire(join(resolve(from), "package.json"))("@playwright/test");

const WIDTH = 1000;
const HEIGHT = 400;
const SCALE = 2;
const QUALITY = 0.9;

const png = (file) => `data:image/png;base64,${readFileSync(join(ROOT, file)).toString("base64")}`;
const ICON = png("Words/Resources/Assets.xcassets/AppIcon.appiconset/icon_512.png");
const BODY = png("Words/Resources/wordy-body.png");

/** One meaning, five languages: the word as the card asks it, and the article the answer adds. */
const WORDS = [
	{ code: "de", name: "German", article: "der", term: "Schmetterling" },
	{ code: "es", name: "Spanish", article: "la", term: "mariposa" },
	{ code: "ja", name: "Japanese", article: "", term: "ちょうちょ" },
	{ code: "fr", name: "French", article: "le", term: "papillon" },
	{ code: "it", name: "Italian", article: "la", term: "farfalla" },
];
const MEANING = "butterfly";

const glyph = (path) =>
	`<svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${path}</svg>`;
const STRIP = [
	[glyph('<path d="M20 11a8 8 0 0 0-14.3-4L3.5 9.5M4 13a8 8 0 0 0 14.3 4l2.2-2.5"/><path d="M3.5 4.5v5h5M20.5 19.5v-5h-5"/>'), "Spaced repetition"],
	[glyph('<path d="M4 5.5h16v11H11l-4.5 3.5v-3.5H4z"/><path d="M8.5 11h.01M12 11h.01M15.5 11h.01"/>'), "AI companion"],
	[glyph('<rect x="2.5" y="7" width="19" height="11" rx="5.5"/><path d="M7.5 10.5v4M5.5 12.5h4M15.5 11.5h.01M17.8 13.7h.01"/>'), "Word games"],
	[glyph('<path d="M12 4v10M8 10.5l4 4 4-4M4.5 16v3.5h15V16"/>'), "Anki import"],
]
	.map(([icon, name]) => `<span style="display:flex;align-items:center;gap:9px">${icon}${name}</span>`)
	.join("");

const PAGE = `<!doctype html><html><head><meta charset="utf-8"><style>
	body { margin: 0; background: transparent; color: #17204a; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", system-ui, sans-serif }
	#banner { position: relative; width: ${WIDTH}px; height: ${HEIGHT}px; box-sizing: border-box; border-radius: 24px; overflow: hidden;
		background: linear-gradient(115deg, #a9dcff 0%, #c3cdfb 50%, #f3b9e2 100%) }
	#strip { position: absolute; inset: auto 0 0 0; height: 72px; box-sizing: border-box; padding: 0 48px; display: flex; align-items: center;
		justify-content: space-between; background: rgba(255,255,255,.42); font-size: 20px; font-weight: 600 }
	.sheet { position: absolute; left: 664px; top: 66px; width: 288px; height: 196px; border-radius: 22px }
	#card { background: #fff; box-shadow: 0 14px 34px rgba(40,40,120,.22); text-align: center }
	#card > * { position: absolute; left: 0; right: 0 }
	.term { font-size: 31px; line-height: 44px; font-weight: 600; letter-spacing: -.4px; white-space: nowrap; display: flex; justify-content: center }
	.article { color: #6b7192; overflow: hidden; display: block }
	#wordy { position: absolute; left: 604px; top: 182px; width: 118px; height: ${(118 * 578) / 679}px }
	#shadow { position: absolute; left: 604px; top: 281px; width: 118px; height: 8px }
</style></head><body><div id="banner">
	<img src="${ICON}" width="196" height="196" style="position:absolute;left:28px;top:66px;filter:drop-shadow(0 10px 20px rgba(40,40,140,.28))">
	<div style="position:absolute;left:236px;top:99px;font-size:76px;line-height:1;font-weight:700;letter-spacing:-2.4px">Words</div>
	<div style="position:absolute;left:236px;top:189px;font-size:24px;line-height:1.35;font-weight:500">Learn words in 31 languages,<br>a little every day.</div>
	<div class="sheet" style="background:#a583f0;transform:rotate(8deg) translate(8px,-2px)"></div>
	<div class="sheet" style="background:#5fb4fb;transform:rotate(4deg) translate(4px,-1px)"></div>
	<div class="sheet" id="card"></div>
	<div id="shadow"></div><div id="wordy"></div>
	<div id="strip">${STRIP}<span style="opacity:.8;font-weight:500">Free for macOS</span></div>
</div></body></html>`;

/** Draws one moment. Everything that moves is a number from 0 to 1. */
function draw({ words, meaning, body, now, next, swap, reveal, hop, squash, smile, blink }) {
	const face = (word, opacity, open) => `
		<div style="opacity:${opacity};top:22px;font-size:15px;line-height:20px;font-weight:600;color:#6b7192">${word.name}</div>
		<div lang="${word.code}" class="term" style="opacity:${opacity};top:${76 - 24 * open}px">
			<span class="article" style="opacity:${open};max-width:${90 * open}px;padding-right:${word.article ? 8 * open : 0}px">${word.article}</span>${word.term}</div>
		<div style="opacity:${opacity * open};top:109px;left:124px;right:124px;height:1.5px;background:#d9dcea"></div>
		<div style="opacity:${opacity * open};top:${128 - 6 * open}px;font-size:28px;line-height:38px;font-weight:500">${meaning}</div>`;
	document.getElementById("card").innerHTML =
		face(words[now], 1 - swap, reveal) + (swap ? face(words[next], swap, 0) : "");

	// Wordy: the picture and the numbers of WordyGeometry in Features/Wordy/WordyView.swift.
	const w = 118;
	const eye = (x) => {
		const cx = x * w;
		const cy = 0.4133 * w * (578 / 679);
		const [ew, eh, pw, ph] = [0.162 * w, 0.227 * w, 0.13 * w, 0.175 * w];
		const arc = `M${cx - ew * 0.475} ${cy + eh * 0.16} Q${cx} ${cy - eh * 0.35} ${cx + ew * 0.475} ${cy + eh * 0.16}`;
		const open = Math.max(0.04, 1 - blink);
		return `<g opacity="${1 - smile}" transform="translate(0 ${cy * (1 - open)}) scale(1 ${open})">
				<rect x="${cx - ew / 2}" y="${cy - eh / 2}" width="${ew}" height="${eh}" rx="${ew / 2}" fill="#fff" style="filter:drop-shadow(0 .5px .7px rgba(0,0,0,.25))"/>
				<rect x="${cx - pw / 2 + 1.4}" y="${cy - ph / 2 - 0.6}" width="${pw}" height="${ph}" rx="${pw / 2}" fill="#101014"/>
				<circle cx="${cx - pw / 2 + 1.4 + 0.042 * w}" cy="${cy - ph / 2 - 0.6 + 0.042 * w}" r="${0.018 * w}" fill="#fff"/></g>
			<path d="${arc}" fill="none" stroke="#141419" stroke-width="${0.026 * w}" stroke-linecap="round" opacity="${smile}"/>`;
	};
	const wordy = document.getElementById("wordy");
	wordy.style.transformOrigin = "50% 100%";
	wordy.style.transform = `translateY(${-30 * hop}px) rotate(-4deg) scale(${1 + squash}, ${1 - squash})`;
	wordy.innerHTML = `<svg width="${w}" height="${(w * 578) / 679}" style="overflow:visible;display:block">
		<image href="${body}" x="${(-6 / 679) * w}" y="${(-6 / 679) * w}" width="${(691 / 679) * w}" height="${(590 / 679) * w}"/>${eye(0.3557)}${eye(0.6753)}</svg>`;
	document.getElementById("shadow").style.cssText =
		`background:radial-gradient(closest-side,rgba(40,30,110,${0.34 - 0.2 * hop}),transparent);transform:scaleX(${0.8 - 0.25 * hop})`;
}

const REST = { swap: 0, reveal: 0, hop: 0, squash: 0, smile: 0, blink: 0 };
const ANSWERED = { ...REST, reveal: 1, smile: 1 };
const ease = (t) => t * t * (3 - 2 * t);

/** The loop opens on an answered card: that is the frame shown where animation is off. */
const steps = WORDS.flatMap((_, now) => {
	const next = (now + 1) % WORDS.length;
	const answer = { now: next, next };
	return [
		{ now, next, ...ANSWERED, ms: 1900 },
		...[0.25, 0.5, 0.75].map((t) => ({ now, next, ...ANSWERED, swap: ease(t), smile: 1 - ease(t), ms: 45 })),
		{ ...answer, ...REST, ms: 620 },
		{ ...answer, ...REST, blink: 0.6, ms: 40 },
		{ ...answer, ...REST, blink: 1, ms: 60 },
		{ ...answer, ...REST, blink: 0.5, ms: 40 },
		{ ...answer, ...REST, ms: 480 },
		{ ...answer, ...REST, squash: 0.07, ms: 60 },
		...[1, 2, 3, 4, 5, 6, 7].map((n) => {
			const t = n / 8;
			return { ...answer, ...REST, reveal: ease(Math.min(1, t * 1.4)), smile: ease(Math.min(1, t * 2)), hop: 4 * t * (1 - t), squash: -0.03 * (1 - t), ms: 40 };
		}),
		{ ...answer, ...ANSWERED, squash: 0.08, ms: 50 },
		{ ...answer, ...ANSWERED, squash: 0.03, ms: 50 },
		{ ...answer, ...ANSWERED, squash: -0.015, ms: 60 },
	];
});

const browser = await chromium.launch({ channel: "chromium" });
const page = await browser.newPage({ viewport: { width: WIDTH, height: HEIGHT }, deviceScaleFactor: SCALE });
await page.setContent(PAGE, { waitUntil: "load" });
// Drawn once and waited for, so that no frame is taken before Wordy's picture is decoded.
await page.evaluate(async (body) => {
	const image = new Image();
	image.src = body;
	await image.decode();
}, BODY);
const show = (step) => page.evaluate(draw, { words: WORDS, meaning: MEANING, body: BODY, ...step });

if (process.argv.includes("--still")) {
	const out = process.argv[process.argv.indexOf("--still") + 1] ?? "banner.png";
	await show(steps[Number(process.argv.at(-1)) || 0]);
	await page.waitForTimeout(100);
	await page.screenshot({ path: out, omitBackground: true });
	await browser.close();
	process.exit();
}

/** The part that moves. A WebP frame's offset is counted in pairs of pixels, so all of it is even. */
const MOVING = { x: 590, y: 48, width: 398, height: 256 };
const FULL = { x: 0, y: 0, width: WIDTH, height: HEIGHT };

const frames = [];
for (const [i, step] of steps.entries()) {
	const clip = i ? MOVING : FULL;
	await show(step);
	if (!i) await page.waitForTimeout(200);
	const shot = await page.screenshot({ clip, omitBackground: true });
	frames.push({ ms: step.ms, clip, shot: `data:image/png;base64,${shot.toString("base64")}` });
}
const images = await page.evaluate(
	({ shots, quality }) =>
		Promise.all(
			shots.map(async (src) => {
				const image = new Image();
				image.src = src;
				await image.decode();
				const canvas = document.createElement("canvas");
				canvas.width = image.width;
				canvas.height = image.height;
				canvas.getContext("2d").drawImage(image, 0, 0);
				return canvas.toDataURL("image/webp", quality);
			}),
		),
	{ shots: frames.map((f) => f.shot), quality: QUALITY },
);

// The download button, the width of the Chrome Web Store badge in Words EX's README.
await page.setViewportSize({ width: 206, height: 58 });
await page.setContent(`<body style="margin:0;background:transparent"><div style="width:206px;height:58px;box-sizing:border-box;border:1px solid #8d8d93;border-radius:10px;
	background:#111114;color:#fff;display:flex;align-items:center;justify-content:center;gap:12px;font-family:-apple-system,system-ui,sans-serif">
	<svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3.5v11.5M7 10.5l5 5 5-5M4 20.5h16"/></svg>
	<span><span style="display:block;font-size:19px;line-height:22px;font-weight:600">Download</span><span style="display:block;font-size:12.5px;line-height:16px;opacity:.8">for macOS, free</span></span></div></body>`);
await page.screenshot({ path: join(ASSETS, "download.png"), omitBackground: true });
await browser.close();

// An animated WebP by hand: https://developers.google.com/speed/webp/docs/riff_container
const u24 = (n) => Buffer.from([n & 255, (n >> 8) & 255, n >> 16]);
const chunk = (type, body) => {
	const size = Buffer.alloc(4);
	size.writeUInt32LE(body.length);
	return Buffer.concat([Buffer.from(type), size, body, Buffer.alloc(body.length % 2)]);
};

/** The picture's own chunks out of the file the canvas gave, without RIFF and VP8X. */
function pixels(url) {
	const file = Buffer.from(url.slice(url.indexOf(",") + 1), "base64");
	const parts = [];
	for (let at = 12; at < file.length; ) {
		const type = file.toString("latin1", at, at + 4);
		const size = file.readUInt32LE(at + 4);
		const end = at + 8 + size + (size % 2);
		if (["ALPH", "VP8 ", "VP8L"].includes(type)) parts.push(file.subarray(at, end));
		at = end;
	}
	return Buffer.concat(parts);
}

const NO_BLEND = 2;
const ALPHA_AND_ANIMATION = 0x12;
const file = chunk(
	"RIFF",
	Buffer.concat([
		Buffer.from("WEBP"),
		chunk("VP8X", Buffer.concat([Buffer.from([ALPHA_AND_ANIMATION, 0, 0, 0]), u24(WIDTH * SCALE - 1), u24(HEIGHT * SCALE - 1)])),
		chunk("ANIM", Buffer.alloc(6)),
		...frames.map(({ clip, ms }, i) =>
			chunk(
				"ANMF",
				Buffer.concat([
					u24((clip.x * SCALE) / 2),
					u24((clip.y * SCALE) / 2),
					u24(clip.width * SCALE - 1),
					u24(clip.height * SCALE - 1),
					u24(ms),
					Buffer.from([NO_BLEND]),
					pixels(images[i]),
				]),
			),
		),
	]),
);
writeFileSync(join(ASSETS, "banner.webp"), file);
console.log(`banner.webp: ${frames.length} frames, ${(file.length / 1e6).toFixed(2)} MB`);
