import { createHash } from "node:crypto";
import { copyFileSync, constants, existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { basename, join } from "node:path";

const home = process.env.HOME!;
const args = process.argv.slice(2);
const opt = (name: string) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : undefined; };
const kit = opt("--kit") ?? join(home, "EmptyRoom Lightroom Kit");
const presetsDir = opt("--presets") ?? join(home, "Photos", "LR Presets");
const fixturesDir = process.env.EMPTYROOM_FIXTURES_DIR ?? join(home, ".cache", "emptyroom-fixtures");
const toolsDir = import.meta.dir;

type Value = number | string | boolean | string[];
type Settings = Record<string, Value>;
interface Case { name: string; tool: string; also?: string[]; settings: Settings }
interface Sweep {
  name: string; tool: string; also?: string[]; unipolar?: boolean; base?: Settings;
  keys?: Record<string, number>; key?: string; values?: number[];
}
const spec = JSON.parse(readFileSync(join(toolsDir, "lightroom-cases.json"), "utf8")) as
  { profile: string; processVersion: string; cases: Case[]; sweeps: Sweep[] };

// ---- sweeps: one case per point ----
const round = (v: number, max: number) => Math.abs(max) <= 10 ? Math.round(v * 100) / 100 : Math.round(v);
function sweepCases(): Case[] {
  const out: Case[] = [];
  for (const s of spec.sweeps) {
    if (s.key && s.values) {
      for (const v of s.values) out.push({ name: `sweep-${s.name}-${v}`, tool: s.tool, also: s.also, settings: { ...s.base, [s.key]: v } });
      continue;
    }
    const points = s.unipolar ? [0.1, 0.25, 0.5, 0.75, 1] : [-1, -0.5, -0.25, 0.25, 0.5, 1];
    for (const f of points) {
      const settings: Settings = { ...s.base };
      for (const [k, max] of Object.entries(s.keys!)) settings[k] = round(max * f, max);
      out.push({ name: `sweep-${s.name}-${f < 0 ? "m" : "p"}${Math.round(Math.abs(f) * 100)}`, tool: s.tool, also: s.also, settings });
    }
  }
  return out;
}
const sweeps = sweepCases();

// ---- fixtures: [set, file stem, path] ----
const fixtures: { set: string; stem: string; path: string }[] = [];
const fixture = (set: string, file: string) => {
  const path = join(fixturesDir, file);
  if (!existsSync(path)) throw new Error(`missing ${path}: run Tools/fixtures.sh`);
  fixtures.push({ set, stem: file.replace(/\.ARW$/, ""), path });
};
fixture("a7ii", "ILCE-7M2__DSC1066.ARW");
fixture("rx100", "DSC-RX100M3_DSC00734.ARW");
for (const [flag, label] of [["--owner-a7ii", "owner-a7ii"], ["--owner-rx100", "owner-rx100"]] as const) {
  args.forEach((arg, i) => {
    if (arg !== flag) return;
    const path = args[i + 1];
    if (!existsSync(path)) throw new Error(`no such raw: ${path}`);
    fixtures.push({ set: "owner", stem: `${label}-${basename(path).replace(/\.arw$/i, "").replace(/[^A-Za-z0-9_-]/g, "_")}`, path });
  });
}

// ---- XMP ----
const esc = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
function xmp(settings: Settings): string {
  const full: Settings = { Version: "15.0", ProcessVersion: spec.processVersion, HasSettings: true, CameraProfile: spec.profile, ...settings };
  const attrs: string[] = [], elems: string[] = [];
  for (const [k, v] of Object.entries(full)) {
    if (Array.isArray(v)) elems.push(`   <crs:${k}><rdf:Seq>${v.map(p => `<rdf:li>${esc(p)}</rdf:li>`).join("")}</rdf:Seq></crs:${k}>`);
    else attrs.push(`   crs:${k}="${typeof v === "boolean" ? (v ? "True" : "False") : esc(String(v))}"`);
  }
  if (!("ToneCurveName2012" in full) && Object.keys(settings).some(k => k.startsWith("ToneCurvePV2012"))) attrs.push(`   crs:ToneCurveName2012="Custom"`);
  return `<x:xmpmeta xmlns:x="adobe:ns:meta/">
 <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
  <rdf:Description rdf:about=""
   xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/"
${attrs.join("\n")}>
${elems.join("\n")}
  </rdf:Description>
 </rdf:RDF>
</x:xmpmeta>
`;
}

// ---- .lrtemplate (a Lua table) ----
function parseLua(src: string): any {
  let i = 0;
  const ws = () => { while (i < src.length) { if (/\s/.test(src[i])) i++; else if (src.startsWith("--", i)) { while (i < src.length && src[i] !== "\n") i++; } else break; } };
  const value = (): any => {
    ws();
    const ch = src[i];
    if (ch === "{") {
      i++;
      const obj: Record<string, any> = {}, list: any[] = [];
      for (;;) {
        ws();
        if (src[i] === "}") { i++; break; }
        const m = /^(?:\[\s*"([^"]*)"\s*\]|([A-Za-z_][A-Za-z0-9_]*))\s*=/.exec(src.slice(i, i + 200));
        if (m) { i += m[0].length; obj[m[1] ?? m[2]] = value(); } else list.push(value());
        ws();
        if (src[i] === "," || src[i] === ";") i++;
      }
      return Object.keys(obj).length ? obj : list;
    }
    if (ch === '"' || ch === "'") {
      let out = ""; i++;
      while (src[i] !== ch) { if (src[i] === "\\") { i++; out += src[i] === "n" ? "\n" : src[i]; } else out += src[i]; i++; }
      i++; return out;
    }
    const m = /^(true|false|nil|-?[0-9.]+(?:[eE][-+]?[0-9]+)?)/.exec(src.slice(i, i + 40));
    if (!m) throw new Error(`unexpected Lua near: ${src.slice(i, i + 30)}`);
    i += m[0].length;
    return m[1] === "true" ? true : m[1] === "false" ? false : m[1] === "nil" ? null : Number(m[1]);
  };
  ws();
  i = src.indexOf("=", i) + 1; // "s = {"
  return value();
}

function presetSettings(path: string, warn: string[]): Settings {
  const raw = parseLua(readFileSync(path, "utf8")).value.settings as Record<string, any>;
  const out: Settings = {};
  for (const [k, v] of Object.entries(raw)) {
    if (v === null) continue;
    if (Array.isArray(v) && k.startsWith("ToneCurve") && v.every(n => typeof n === "number") && v.length % 2 === 0) {
      out[k] = Array.from({ length: v.length / 2 }, (_, j) => `${v[2 * j]}, ${v[2 * j + 1]}`);
    } else if (typeof v === "object") warn.push(`${basename(path)}: skipped ${k}`);
    else out[k] = v;
  }
  return out;
}

function findTemplates(dir: string): string[] {
  const out: string[] = [];
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    const p = join(dir, e.name);
    if (e.isDirectory()) out.push(...findTemplates(p)); else if (e.name.endsWith(".lrtemplate")) out.push(p);
  }
  return out;
}
const spread = <T,>(list: T[], n: number) => list.length <= n ? list : Array.from({ length: n }, (_, j) => list[Math.floor((j * list.length) / n)]);

// ---- build ----
mkdirSync(kit, { recursive: true });
mkdirSync(join(kit, "exports"), { recursive: true });

// Adds to the kit: a file that is already there (raw and sidecar) is never rewritten, so what the
// owner exported once stays valid. Every new raw gets its own ImageUniqueID (md5 of its file name), or
// Lightroom dedupes the byte-identical copies on import.
let added = 0;
const put = (stem: string, rawPath: string, settings: Settings) => {
  const dest = join(kit, `${stem}.ARW`);
  if (existsSync(dest)) return;
  copyFileSync(rawPath, dest, constants.COPYFILE_FICLONE);
  const id = createHash("md5").update(`${stem}.ARW`).digest("hex");
  const r = Bun.spawnSync(["exiftool", "-q", "-overwrite_original", `-ImageUniqueID=${id}`, dest]);
  if (r.exitCode !== 0) throw new Error(`exiftool failed on ${dest}: ${r.stderr.toString()}`);
  writeFileSync(join(kit, `${stem}.xmp`), xmp(settings));
  added++;
};

for (const fx of fixtures) {
  for (const c of [...spec.cases, ...sweeps]) {
    const on = fx.set === "a7ii" ? fx.stem === "ILCE-7M2__DSC1066" : (c.also ?? []).includes(fx.set);
    if (!on) continue;
    put(`${fx.stem}__${c.name}`, fx.path, c.settings);
  }
}
writeFileSync(join(kit, "sweeps.json"), JSON.stringify({ cases: sweeps.map(({ name, tool, settings }) => ({ name, tool, settings })) }, null, 1));

// presets: 10 VSCO + 10 SMAL, evenly spread over the sorted list, on the a7 II fixture
const warn: string[] = [];
const presetCases: any[] = [];
if (existsSync(presetsDir)) {
  const dirs = (root: string, ...tails: string[]) => readdirSync(root, { withFileTypes: true }).filter(e => e.isDirectory()).map(e => join(root, e.name, ...tails));
  const vsco = dirs(presetsDir).filter(d => basename(d).startsWith("VSCO_Film"))
    .flatMap(d => readdirSync(join(d, "Develop Presets")).filter(n => /Standard|Toolkit/.test(n)).map(n => join(d, "Develop Presets", n)));
  const smal = dirs(presetsDir).filter(d => basename(d).startsWith("SMAL"))
    .flatMap(d => readdirSync(d).map(n => join(d, n, "Lightroom"))).filter(existsSync)
    .flatMap(d => readdirSync(d).map(n => join(d, n)));
  for (const [pack, slug, roots] of [["VSCO Film", "vsco", vsco], ["SMAL", "smal", smal]] as const) {
    const templates = roots.flatMap(findTemplates).sort();
    spread(templates, 10).forEach((t, j) => {
      const settings = presetSettings(t, warn);
      const title = basename(t, ".lrtemplate");
      const name = `preset-${slug}-${String(j + 1).padStart(2, "0")}-${title.replace(/[^A-Za-z0-9]+/g, "-").replace(/^-|-$/g, "").slice(0, 40)}`;
      put(`ILCE-7M2__DSC1066__${name}`, fixtures[0].path, settings);
      presetCases.push({ name, tool: "Presets", pack, title, settings });
    });
  }
  writeFileSync(join(kit, "presets.json"), JSON.stringify({ cases: presetCases }, null, 1));
} else console.warn(`note: ${presetsDir} not found, kit has no preset cases`);

const photos = readdirSync(kit).filter(f => /\.ARW$/i.test(f)).length;
writeFileSync(join(kit, "README.txt"), readme(photos, presetCases.length, fixtures.some(f => f.set === "owner")));
console.log(`kit: ${kit}\n${photos} photos (${presetCases.length} presets, ${sweeps.length} sweep cases), ${spec.cases.length} cases; ${added} new files`);
if (warn.length) console.log(`skipped ${warn.length} non-numeric preset keys, e.g. ${warn.slice(0, 3).join("; ")}`);

// Every raw must be distinct to Lightroom: no two kit files share an md5.
const seen = new Map<string, string>();
for (const f of readdirSync(kit).filter(f => /\.ARW$/i.test(f)).sort()) {
  const sum = createHash("md5").update(readFileSync(join(kit, f))).digest("hex");
  if (seen.has(sum)) throw new Error(`${f} is byte-identical to ${seen.get(sum)}`);
  seen.set(sum, f);
}
console.log(`${seen.size} raws, all distinct md5`);

if (args.includes("--chart-trial")) chartTrial();

// ---- chart trial: two synthetic files, to see whether Lightroom (cloud) applies a sidecar to a non-raw ----
function tiff16(w: number, h: number, pixel: (x: number, y: number) => [number, number, number]): Buffer {
  const data = Buffer.alloc(w * h * 6);
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const p = pixel(x, y);
    for (let c = 0; c < 3; c++) data.writeUInt16LE(Math.round(p[c] * 65535), (y * w + x) * 6 + c * 2);
  }
  const entries: [number, number, number, number][] = [ // tag, type (3 SHORT, 4 LONG), count, value
    [256, 4, 1, w], [257, 4, 1, h], [258, 3, 3, 0], [259, 3, 1, 1], [262, 3, 1, 2], [273, 4, 1, 0], [277, 3, 1, 3],
    [278, 4, 1, h], [279, 4, 1, data.length], [284, 3, 1, 1],
  ];
  const ifdAt = 8 + data.length, bitsAt = ifdAt + 2 + entries.length * 12 + 4;
  const head = Buffer.alloc(8); head.write("II"); head.writeUInt16LE(42, 2); head.writeUInt32LE(ifdAt, 4);
  const ifd = Buffer.alloc(bitsAt - ifdAt + 6); ifd.writeUInt16LE(entries.length, 0);
  entries.forEach(([tag, type, count, value], i) => {
    const o = 2 + i * 12;
    ifd.writeUInt16LE(tag, o); ifd.writeUInt16LE(type, o + 2); ifd.writeUInt32LE(count, o + 4);
    if (type === 3 && count === 1) ifd.writeUInt16LE(value, o + 8); else ifd.writeUInt32LE(tag === 273 ? 8 : tag === 258 ? bitsAt : value, o + 8);
  });
  for (let c = 0; c < 3; c++) ifd.writeUInt16LE(16, bitsAt - ifdAt + c * 2);
  return Buffer.concat([head, data, ifd]);
}

function chartTrial() {
  const dir = join(kit, "chart-trial");
  mkdirSync(dir, { recursive: true });
  // Gray ramp: 17 steps 0..100%. Colour grid: 6 hues x 5 saturation/lightness rows.
  const ramp = (x: number, _y: number): [number, number, number] => { const v = Math.min(16, Math.floor((x / 1700) * 17)) / 16; return [v, v, v]; };
  const hsl = (h: number, s: number, l: number): [number, number, number] => {
    const a = s * Math.min(l, 1 - l), f = (n: number) => { const k = (n + h / 30) % 12; return l - a * Math.max(-1, Math.min(k - 3, 9 - k, 1)); };
    return [f(0), f(8), f(4)];
  };
  const grid = (x: number, y: number): [number, number, number] => {
    const col = Math.min(11, Math.floor(x / 200)), row = Math.min(4, Math.floor(y / 200));
    return hsl(col * 30, [0.25, 0.5, 0.75, 1, 1][row], [0.5, 0.5, 0.5, 0.5, 0.3][row]);
  };
  const files: [string, Buffer, Settings][] = [
    ["chart-gray-ramp", tiff16(1700, 400, ramp), { Exposure2012: 1, Contrast2012: 50 }],
    ["chart-color-grid", tiff16(2400, 1000, grid), { Saturation: -50, Vibrance: 50, Temperature: 4000, WhiteBalance: "Custom", Tint: 0 }],
  ];
  for (const [stem, data, settings] of files) {
    writeFileSync(join(dir, `${stem}.tif`), data);
    writeFileSync(join(dir, `${stem}.xmp`), xmp(settings));
  }
  console.log(`chart trial: ${dir} (${files.map(f => f[0]).join(", ")})`);
}

function readme(n: number, presets: number, owner: boolean): string {
  return `EMPTYROOM LIGHTROOM KIT
======================

What this is: ${n} raw photos, each with an .xmp file next to it that sets one case's develop
settings (white balance, tone curve, color mixer, crop, presets, ...). You import them into
Lightroom, export them, and EmptyRoom compares its own render of every case to Lightroom's.
You do this once. Lightroom's own look is the reference, so nothing here needs your eye.
${owner ? "" : "\nThis kit has no photos of your own yet; rebuild it with --owner-a7ii FILE / --owner-rx100 FILE to add some.\n"}
Time: about 10 minutes of clicking plus however long Lightroom takes to export ${n} photos.
Do not edit, rename or move any file in this folder. Do not use the presets or exports outside it.

STEPS, Lightroom Classic (use this if you have it)
--------------------------------------------------
1. Lightroom Classic > File > New Catalog... Make a throwaway catalog (say, "EmptyRoom kit")
   so nothing lands in your real one. Delete it afterwards.
2. File > Import Photos and Video... In the left panel pick this folder:
       ~/EmptyRoom Lightroom Kit
   Untick "Include Subfolders" (so exports/ is skipped).
3. Top of the import window: choose ADD (not Copy, not Move). Copy or Move would change files
   in this folder or lose the .xmp files.
4. Right panel: File Handling > Build Previews = Minimal; File Renaming = Do not rename
   files; Apply During Import > Develop Settings = None, Metadata = None, no keywords.
   (The .xmp files are read anyway; "None" only stops Lightroom adding its own settings.)
5. Click Import. Wait until all ${n} photos show in Library > Grid.
6. CHECK that the settings arrived: open one photo whose name ends in __exposure-max in the
   Develop module. Exposure must read +5.00 and Profile "Adobe Standard". Then open
   __wb-cool: Temp must read 3000. If either is at its default, stop and tell the lead: the
   sidecars were not read (Photo > Metadata > Read Metadata from Files on all photos fixes it,
   then check again).
7. Library > Grid: Edit > Select All (Cmd+A). Then File > Export... (Cmd+Shift+E) with these
   settings, exactly:
     Export To:            Specific folder   ~/EmptyRoom Lightroom Kit/exports
                           Put in Subfolder: off. Add to This Catalog: off.
     Existing Files:       Overwrite WITHOUT WARNING
     File Naming:          Rename To: Filename (keep the original name)
     File Settings:        Image Format TIFF. Compression None (or ZIP, both lossless).
                           Color Space Display P3 (if your version has no Display P3, pick
                           sRGB; the compare converts either).  Bit Depth 16 bits/component.
     Image Sizing:         Resize to Fit: OFF (full size).
     Output Sharpening:    OFF.
     Metadata:             leave as is, but tick no "write keywords" options (metadata
                           never changes pixels).
     Post-Processing:      Do nothing. Watermarking: off.
8. Export. When it finishes, ~/EmptyRoom Lightroom Kit/exports/ holds ${n} .tif files with the
   same names as the raws. Done: tell the lead, or run Tools/lightroom-compare.sh yourself.
9. Why 16-bit TIFF, Display P3, full size: TIFF is lossless, 16-bit avoids banding in the
   extreme cases, Display P3 is the color space EmptyRoom renders into so nothing is converted
   between the two, and full size lets the compare shrink both sides the same way. No
   sharpening or resizing means the numbers measure the develop settings only.

STEPS, Lightroom (the cloud app, no Classic)
--------------------------------------------
Lightroom (cloud) has no TIFF export, so the result is a little less exact (8-bit JPEG).
Every raw in this folder has its own ImageUniqueID, so Lightroom imports all ${n} and does not
merge look-alike copies; the photo count after import must read ${n}.
1. In Lightroom, Add Photos > From Folder... pick ~/EmptyRoom Lightroom Kit (not exports/).
   If asked, do not apply a preset or copyright and do not delete originals.
2. Check as in step 6 above: __exposure-max shows Exposure +5.00 and __wb-cool Temp 3000 in
   Edit > Light / Color. If the settings did not come through, stop and tell the lead.
3. Select all photos in the grid, then Share icon > Export... (Cmd+Shift+E).
4. File Settings: File Type JPG, Quality 100, Color Space sRGB, Size Maximum Available (full
   size), Resolution leave, Metadata leave. Name: Filename (the original file names).
5. Export to any folder, then move all the .jpg files into
       ~/EmptyRoom Lightroom Kit/exports/
   without renaming them.

AFTER THE EXPORT
----------------
From the emptyroom repo:   Tools/lightroom-compare.sh
It prints a table with the mean and 95th-percentile color difference (CIEDE2000) per case and
writes ~/EmptyRoom Lightroom Kit/compare/contact-sheet.png, EmptyRoom next to Lightroom for
the 8 worst cases. Mean difference of 2 or less passes, up to 3 is close, more fails.
Keep this folder and its exports/ until the lead says the compare is done; the exports are the
reference for every later render change. Never put this folder, its presets or exports in git.
`;
}
