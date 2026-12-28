/**
 * The picture behind the disk image's window: Wordy between the app and the Applications folder.
 *
 *   node Scripts/dmg/background.mjs     writes Scripts/dmg/background.tiff, for 1x and 2x screens
 *
 * Finder draws the two icons and their names on top, where window.applescript puts them, so nothing
 * here may sit under them. It writes the names in black over any picture, in dark mode too: the
 * background has to stay light.
 *
 * Playwright is borrowed from a Words EX checkout, as in readme-banner.mjs.
 */
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(HERE, "../..");
const from = process.env.PLAYWRIGHT_FROM ?? join(ROOT, "../Words EX");
const { chromium } = createRequire(join(resolve(from), "package.json"))("@playwright/test");

const WIDTH = 660;
const HEIGHT = 400;
const BODY = `data:image/png;base64,${readFileSync(join(ROOT, "Words/Resources/wordy-body.png")).toString("base64")}`;

/** Wordy with open eyes, by the numbers of WordyGeometry in Features/Wordy/WordyView.swift. */
function wordy(left, top, w) {
	const h = (w * 578) / 679;
	const [ew, eh, pw, ph] = [0.162 * w, 0.227 * w, 0.13 * w, 0.175 * w];
	const eye = (fraction) => {
		const cx = fraction * w;
		const cy = 0.4133 * h;
		const px = cx - pw / 2 + 0.012 * w; // a glance at the folder
		const py = cy - ph / 2;
		return `<rect x="${cx - ew / 2}" y="${cy - eh / 2}" width="${ew}" height="${eh}" rx="${ew / 2}" fill="#fff"/>
			<rect x="${px}" y="${py}" width="${pw}" height="${ph}" rx="${pw / 2}" fill="#101014"/>
			<circle cx="${px + 0.042 * w}" cy="${py + 0.042 * w}" r="${0.018 * w}" fill="#fff"/>`;
	};
	return `<svg style="position:absolute;left:${left}px;top:${top}px;overflow:visible" width="${w}" height="${h}">
		<image href="${BODY}" x="${(-6 / 679) * w}" y="${(-6 / 679) * w}" width="${(691 / 679) * w}" height="${(590 / 679) * w}"/>${eye(0.3557)}${eye(0.6753)}</svg>`;
}

const PAGE = `<!doctype html><meta charset="utf-8"><body style="margin:0;position:relative;width:${WIDTH}px;height:${HEIGHT}px;overflow:hidden;
	background:linear-gradient(115deg,#cfeaff 0%,#dfe4fd 50%,#fadcf0 100%);font-family:-apple-system,BlinkMacSystemFont,system-ui,sans-serif">
	<div style="position:absolute;top:42px;left:0;right:0;text-align:center;font-size:24px;line-height:32px;font-weight:600;letter-spacing:-.3px;color:#17204a">Drag Words to Applications</div>
	<div style="position:absolute;left:282px;top:275px;width:96px;height:10px;background:radial-gradient(closest-side,rgba(40,30,110,.26),transparent)"></div>
	${wordy(280, 194, 100)}
	<svg style="position:absolute;inset:0" width="${WIDTH}" height="${HEIGHT}" fill="none" stroke="#6a63d9" stroke-width="4" stroke-linecap="round" stroke-linejoin="round">
		<path d="M238 168 Q330 96 414 158" stroke-dasharray="0.1 11"/><path d="M405 162 L420 164 L419 149"/></svg>
</body>`;

const folder = mkdtempSync(join(tmpdir(), "words-dmg-"));
const browser = await chromium.launch({ channel: "chromium" });
const files = [];
for (const scale of [1, 2]) {
	const page = await browser.newPage({ viewport: { width: WIDTH, height: HEIGHT }, deviceScaleFactor: scale });
	await page.setContent(PAGE, { waitUntil: "load" });
	const file = join(folder, `${scale}x.png`);
	await page.screenshot({ path: file });
	// The size in points: without it Finder draws the 2x picture twice as large.
	execFileSync("sips", ["-s", "dpiWidth", String(72 * scale), "-s", "dpiHeight", String(72 * scale), file], { stdio: "ignore" });
	files.push(file);
}
execFileSync("tiffutil", ["-cathidpicheck", ...files, "-out", join(HERE, "background.tiff")], { stdio: "ignore" });
rmSync(folder, { recursive: true });
// Closing the browser can hang for minutes; leaving takes it along.
process.exit();
