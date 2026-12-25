// Turns a post's design into a 1080 x 1350 picture (as SVG). The agent only picks a layout and writes the words.
// The backgrounds are ready pictures made from the website's own art, kept in site/ig.
const W = {"tiro":[260,319,412,605,531,814,751,239,397,397,458,581,297,353,297,377,563,372,530,523,581,547,571,503,539,570,297,297,581,581,581,412,916,679,637,721,774,640,607,788,840,370,329,715,614,969,793,802,592,802,693,547,680,767,678,1012,696,620,656,409,377,409,584,400,360,493,580,471,589,497,330,548,596,298,282,550,292,896,603,571,588,578,410,424,362,583,502,764,520,499,496,395,304,395,581],"mukta":[228,257,351,618,545,809,675,195,306,306,362,557,230,280,226,370,585,394,488,496,551,525,539,495,515,532,238,235,486,453,486,439,965,618,559,566,650,512,493,627,648,267,283,600,464,826,671,698,548,696,560,526,506,654,599,861,599,566,528,298,318,298,510,371,213,500,558,455,554,514,357,558,560,266,263,507,249,844,554,552,550,554,384,425,376,554,492,743,491,500,416,325,234,325,580],"brico":[223,303,381,633,647,992,754,187,329,329,456,534,212,359,252,365,670,360,613,611,638,615,662,517,661,658,262,237,534,534,534,425,1004,712,692,685,705,632,601,729,730,303,382,697,509,955,790,725,654,726,688,658,579,733,682,1001,719,662,576,329,365,329,585,543,283,595,648,571,649,587,408,607,643,286,288,605,283,963,643,612,648,649,446,549,406,634,585,881,587,608,537,347,277,347,534]};
const X = {"tiro":{"é":497,"è":497,"‘":222,"’":222,"“":417,"”":417,"–":500,"…":831,"×":581,"·":297,"°":463,"½":718,"¼":707},"mukta":{"é":514,"è":514,"‘":220,"’":220,"“":443,"”":443,"–":507,"…":732,"×":430,"·":212,"°":397,"½":859,"¼":826},"brico":{"é":587,"è":587,"‘":219,"’":219,"“":426,"”":426,"–":545,"…":795,"×":534,"·":252,"°":364,"½":962,"¼":965}};
export const SCENES = ["hills", "hills-shelf", "hills-tea-cup", "hills-kalimpong-black-tea", "hills-kalimpong-coffee", "hills-dalle-paste", "hills-assam-black-tea", "hills-dalle-pickle", "hills-large-cardamom", "hills-dried-shiitake", "plain-tea-cup", "plain-dalle-heap", "plain-two-teas", "plain-kalimpong-black-tea", "plain-kalimpong-coffee", "plain-dalle-paste", "plain-assam-black-tea", "plain-dalle-pickle", "plain-large-cardamom", "plain-dried-shiitake"];
const FAM = { tiro: "Tiro Devanagari Hindi", mukta: "Mukta SemiBold", brico: "Bricolage Grotesque 96pt ExtraBold" };
const INK = "#0a2b21", SUN = "#f4b02e", CREAM = "#f6f1e4";
const TONES = { green: ["#0c3e2f", CREAM, SUN], cream: [CREAM, INK, "#0c5a3e"], sun: [SUN, INK, INK], chilli: ["#9c2b1c", CREAM, "#ffd27a"] };
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
// letters the fonts do not have are swapped or dropped, so a picture never shows an empty box
export const clean = (s) => String(s ?? "").replace(/₹\s*/g, "Rs ").replace(/—/g, ", ").replace(/\s+,/g, ",").replace(/'/g, "’").replace(/"([^"]*)"/g, "“$1”").replace(/[^\x20-\x7eéè‘’“”–…×·°½¼]/g, "").replace(/\s+/g, " ").trim();
const wide = (f, s) => [...s].reduce((t, c) => { const i = c.charCodeAt(0) - 32; return t + (X[f][c] ?? W[f][i] ?? 600); }, 0) / 1000;
function wrap(f, text, size, max) {
  const out = []; let line = "";
  for (const w of text.split(" ")) { const t = line ? line + " " + w : w; if (wide(f, t) * size > max && line) { out.push(line); line = w; } else line = t; }
  if (line) out.push(line);
  // no lonely last word: narrow the box until the lines are even
  if (out.length > 1 && out.length < 6) for (let m = max * .96; m > max * .55; m *= .96) { const l = []; let k = ""; for (const w of text.split(" ")) { const t = k ? k + " " + w : w; if (wide(f, t) * size > m && k) { l.push(k); k = w; } else k = t; } l.push(k); if (l.length > out.length) break; out.splice(0, out.length, ...l); }
  return out;
}
// the biggest size that fits in the lines allowed
export function fit(f, text, max, lines, from, to) {
  for (let s = from; s >= to; s -= 2) { const l = wrap(f, text, s, max); if (l.length <= lines && l.every((x) => wide(f, x) * s <= max)) return { s, l }; }
  return { s: to, l: wrap(f, text, to, max), over: true };
}
const block = (f, b, x, y, fill, gap, anchor = "middle", extra = "") => b.l.map((t, i) => `<text x="${x}" y="${(y + i * b.s * gap).toFixed(1)}" font-family="${FAM[f]}"${f === "mukta" ? ` font-weight="600"` : ""} font-size="${b.s}" fill="${fill}" text-anchor="${anchor}"${extra}>${esc(t)}</text>`).join("");
const mark = (x, y, w, fill, line) => `<g transform="translate(${x} ${y}) scale(${w / 120})"><circle cx="98" cy="16" r="10" fill="${SUN}"/><path d="M57 8 31 40 22 32 4 52V82C22 75 42 77 57 88ZM63 8 89 40 98 32 116 52V82C98 75 78 77 63 88Z" fill="${fill}"/><path d="M13 60C27 55 41 57 50 63M13 70C27 65 41 67 50 73M107 60C93 55 79 57 70 63M107 70C93 65 79 67 70 73" fill="none" stroke="${line}" stroke-width="3.4" stroke-linecap="round"/></g>`;
const LW = 335; // the logo with its name
const logo = (x, y, fill, line) => mark(x, y - 46, 62, fill, line) + `<text x="${x + 80}" y="${y}" font-family="${FAM.brico}" font-weight="800" font-size="46" fill="${fill}">Kalimpahar</text>`;
const star = (x, y, r, fill) => { let p = ""; for (let i = 0; i < 10; i++) { const a = Math.PI * (i / 5 - .5), q = i % 2 ? r * .42 : r; p += (i ? "L" : "M") + (x + q * Math.cos(a)).toFixed(1) + " " + (y + q * Math.sin(a)).toFixed(1); } return `<path d="${p}Z" fill="${fill}"/>`; };
const hill = (c1, c2) => `<path d="M0 1180C190 1090 330 1100 520 1160S860 1240 1080 1130V1350H0Z" fill="${c1}"/><path d="M0 1262C210 1206 380 1216 560 1252S900 1296 1080 1236V1350H0Z" fill="${c2}"/>`;

// what is wrong with a design, in plain words, or an empty list
export function problems(d) {
  const p = [], head = clean(d.headline), line = clean(d.line);
  if (d.layout === "ready") return /^https:\/\//.test(d.photo ?? "") ? [] : ["A ready picture needs its address in photo."];
  if (!["scene", "words", "steps", "review", "photo"].includes(d.layout)) return ["Unknown layout."];
  if (!head) p.push("The picture needs a headline."); if (d.layout !== "review" && head.length > 64) p.push("The headline is over 64 letters."); if (d.layout === "review" && head.length > 220) p.push("The review is over 220 letters. Pick the best part of it."); if (line.length > 90) p.push("The line is over 90 letters.");
  if (d.layout === "scene" && !SCENES.includes(d.scene)) p.push("Unknown scene."); if (d.layout === "photo" && !/^https:\/\//.test(d.photo ?? "")) p.push("A photo layout needs a photo.");
  if (["words", "steps", "review"].includes(d.layout) && d.tone && !TONES[d.tone]) p.push("Unknown tone."); if (d.layout === "steps" && !(d.steps?.length >= 2 && d.steps.length <= 4 && d.steps.every((s) => clean(s) && clean(s).length <= 90))) p.push("Steps need 2 to 4 short lines, each under 90 letters.");
  return p;
}
// bg is the background picture as a data address, for scene and photo layouts
export function draw(d, bg = "") {
  const head = clean(d.headline), line = clean(d.line), open = `<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="1080" height="1350" viewBox="0 0 1080 1350">`, pic = bg ? `<image width="1080" height="1350" preserveAspectRatio="xMidYMid slice" xlink:href="${bg}"/>` : "";
  if (d.layout === "ready") return open + pic + "</svg>";
  if (d.layout === "scene") {
    const plain = d.scene.startsWith("plain"), shelf = d.scene === "hills-shelf", bare = d.scene === "hills", h = fit("tiro", head, 900, 2, bare ? 132 : 122, 62), l = line ? fit("mukta", line, 820, 2, 44, 34) : null;
    const y = (h.l.length > 1 ? 150 : 188) + (bare ? 40 : 0), y2 = y + (h.l.length - 1) * h.s * 1.06 + h.s * .28 + 52, foot = shelf ? 0 : 1282, link = d.link && !shelf ? `<text x="540" y="1200" font-family="${FAM.mukta}" font-weight="600" font-size="42" fill="${plain ? "#0c5a3e" : "#ffd27a"}" text-anchor="middle">kalimpahar.com${d.link === "prebook" ? "/prebook" : ""}</text>` : "";
    return open + pic + block("tiro", h, 540, y, INK, 1.06) + (l ? block("mukta", l, 540, y2, INK, 1.24) : "") + link + (foot ? logo(540 - LW / 2, foot, plain ? INK : "#fff", plain ? "#d9ddd2" : "#0f3b2e") : "") + "</svg>";
  }
  if (d.layout === "photo") {
    const low = d.at !== "top", h = fit("tiro", head, 900, 3, 116, 60), l = line ? fit("mukta", line, 880, 2, 42, 34) : null, tall = h.l.length * h.s * 1.06 + (l ? l.l.length * l.s * 1.24 + 20 : 0), y = low ? 1200 - tall + h.s * .8 : 90 + h.s * .8;
    return open + `<defs><linearGradient id="g" x1="0" y1="${low ? 0 : 1}" x2="0" y2="${low ? 1 : 0}"><stop offset=".38" stop-color="#06180f" stop-opacity="0"/><stop offset=".72" stop-color="#06180f" stop-opacity=".62"/><stop offset="1" stop-color="#06180f" stop-opacity=".86"/></linearGradient><linearGradient id="f" x1="0" y1="0" x2="0" y2="1"><stop offset=".82" stop-color="#06180f" stop-opacity="0"/><stop offset="1" stop-color="#06180f" stop-opacity=".7"/></linearGradient></defs>` + pic + `<rect width="1080" height="1350" fill="url(#g)"/>` + (low ? "" : `<rect width="1080" height="1350" fill="url(#f)"/>`) + block("tiro", h, 90, y, "#fff", 1.06, "start") + (l ? block("mukta", l, 90, y + (h.l.length - 1) * h.s * 1.06 + h.s * .28 + 50, "#fff", 1.24, "start") : "") + logo(90, 1282, "#fff", "#1c2c24") + "</svg>";
  }
  const tone = TONES[d.tone] ? d.tone : d.layout === "steps" ? "cream" : "green", [paper, ink, hot] = TONES[tone], base = open + `<rect width="1080" height="1350" fill="${paper}"/>`;
  if (d.layout === "steps") {
    const h = fit("tiro", head, 900, 2, 108, 60), st = d.steps.map((s) => fit("mukta", clean(s), 760, 3, 44, 36)), y0 = 150 + (h.l.length - 1) * h.s * 1.04, room = 1080 - (y0 + 90), all = st.reduce((t, b) => t + b.l.length * b.s * 1.26, 0), gap = Math.min(76, (room - all) / st.length);
    let y = y0 + 60 + gap, o = ""; st.forEach((b, i) => { o += `<text x="90" y="${(y + 72).toFixed(1)}" font-family="${FAM.tiro}" font-size="112" fill="${hot}">${i + 1}</text>` + block("mukta", b, 230, y + (b.l.length === 1 ? 56 : 34), ink, 1.26, "start"); y += Math.max(96, b.l.length * b.s * 1.26) + gap; });
    return base + (tone === "cream" ? hill("#cfe0d5", "#0c3e2f") : "") + block("tiro", h, 90, 150, ink, 1.04, "start") + o + logo(90, tone === "cream" ? 1318 : 1282, tone === "cream" ? "#fff" : ink, tone === "cream" ? "#0c3e2f" : paper) + "</svg>";
  }
  if (d.layout === "review") {
    const h = fit("tiro", "“" + head.replace(/^“|”$/g, "") + "”", 900, 7, 96, 50), n = Math.max(0, Math.min(5, Math.round(d.rating || 0))), tall = h.l.length * h.s * 1.14, y = 600 - tall / 2 + h.s * .8;
    return base + (n ? [...Array(n)].map((_, i) => star(114 + i * 62, 170, 26, tone === "sun" ? INK : SUN)).join("") : "") + block("tiro", h, 90, y, ink, 1.14, "start") + (line ? `<text x="90" y="${(y + tall + 34).toFixed(1)}" font-family="${FAM.mukta}" font-weight="600" font-size="44" fill="${hot}">${esc(line)}</text>` : "") + logo(90, 1262, ink, paper) + "</svg>";
  }
  const h = fit("tiro", head, 900, 5, 168, 76), l = line ? fit("mukta", line, 860, 3, 48, 36) : null, tall = h.l.length * h.s * 1.02 + (l ? 34 + l.l.length * l.s * 1.28 : 0), y = 610 - tall / 2 + h.s * .8;
  return base + block("tiro", h, 90, y, ink, 1.02, "start") + (l ? block("mukta", l, 90, y + (h.l.length - 1) * h.s * 1.02 + h.s * .3 + 66, hot, 1.28, "start") : "") + logo(90, 1262, ink, paper) + "</svg>";
}

// a tall picture for the story: the post itself, with where to find it. Links cannot be tapped in a story made this way, so the words say where to go.
export function story(bg, goal) {
  const say = goal === "prebook" ? "Link in our bio" : "See it on our page";
  return `<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="1080" height="1920" viewBox="0 0 1080 1920"><defs><clipPath id="r"><rect x="110" y="386" width="860" height="1075" rx="38"/></clipPath></defs><rect width="1080" height="1920" fill="#0c3e2f"/><path d="M0 1560C190 1470 330 1480 520 1540S860 1620 1080 1510V1920H0Z" fill="#0a3427"/><path d="M0 1690C210 1634 380 1644 560 1680S900 1724 1080 1664V1920H0Z" fill="#082b20"/>`
    + block("tiro", { s: 112, l: ["New post"] }, 540, 326, CREAM, 1) + `<image x="110" y="386" width="860" height="1075" clip-path="url(#r)" preserveAspectRatio="xMidYMid slice" xlink:href="${bg}"/>`
    + block("mukta", { s: 52, l: [say] }, 540, 1546, SUN, 1) + "</svg>";
}
