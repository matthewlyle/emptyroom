import { copyFileSync, constants, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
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
const spec = JSON.parse(readFileSync(join(toolsDir, "lightroom-cases.json"), "utf8")) as
  { profile: string; processVersion: string; cases: Case[] };

// ---- fixtures: [set, file stem, path] ----
const fixtures: { set: string; stem: string; path: string }[] = [];
const fixture = (set: string, file: string) => {
  const path = join(fixturesDir, file);
  if (!existsSync(path)) throw new Error(`missing ${path}: run Tools/fixtures.sh`);
  fixtures.push({ set, stem: file.replace(/\.ARW$/, ""), path });
};
fixture("a7iii", "ILCE-7M3__DSC0009.ARW");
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
  if (Object.keys(settings).some(k => k.startsWith("ToneCurvePV2012"))) attrs.push(`   crs:ToneCurveName2012="Custom"`);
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
for (const f of readdirSync(kit)) if (/\.(ARW|xmp)$/i.test(f) || f === "presets.json" || f === "README.txt") rmSync(join(kit, f));

const put = (stem: string, rawPath: string, settings: Settings) => {
  copyFileSync(rawPath, join(kit, `${stem}.ARW`), constants.COPYFILE_FICLONE);
  writeFileSync(join(kit, `${stem}.xmp`), xmp(settings));
};

let files = 0;
for (const fx of fixtures) {
  for (const c of spec.cases) {
    const on = fx.set === "a7iii" ? fx.stem === "ILCE-7M3__DSC0009" : (c.also ?? []).includes(fx.set);
    if (!on) continue;
    put(`${fx.stem}__${c.name}`, fx.path, c.settings);
    files++;
  }
}

// presets: 10 VSCO + 10 SMAL, evenly spread over the sorted list, on the a7 III fixture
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
      put(`ILCE-7M3__DSC0009__${name}`, fixtures[0].path, settings);
      presetCases.push({ name, tool: "Presets", pack, title, settings });
      files++;
    });
  }
  writeFileSync(join(kit, "presets.json"), JSON.stringify({ cases: presetCases }, null, 1));
} else console.warn(`note: ${presetsDir} not found, kit has no preset cases`);

const photos = files;
writeFileSync(join(kit, "README.txt"), readme(photos, presetCases.length, fixtures.some(f => f.set === "owner")));
console.log(`kit: ${kit}\n${photos} photos (${presetCases.length} presets), ${spec.cases.length} cases`);
if (warn.length) console.log(`skipped ${warn.length} non-numeric preset keys, e.g. ${warn.slice(0, 3).join("; ")}`);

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
1. In Lightroom, Add Photos > From Folder... pick ~/EmptyRoom Lightroom Kit (not exports/).
   If asked, do not apply a preset or copyright and do not delete originals.
2. Check as in step 6 above: __exposure-max shows Exposure +5.00 and __wb-cool Temp 3000 in
   Edit > Light / Color. If the settings did not come through, stop and tell the lead.
3. Select all photos in the grid, then Share icon > Export... (Cmd+Shift+E).
4. File Settings: File Type JPG, Quality 100, Color Space Display P3 (else sRGB), Size
   Maximum Available (full size), Resolution leave, Metadata leave. Name: Filename.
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
