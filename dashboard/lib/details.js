// The Details page: where the data comes from and which versions drew the pages.
// One implementation for the Quarto site (details.qmd) and the single-page
// artifact. When the data backend is a snapshot, the page also says when and from
// where the snapshot was taken and lists every file with its size and checksum.

import {
  el, gl, keyValue, dataTable, fmt, HF_REPO, HF_PAGE, VERSIONS, DATA_ORIGIN, sector, snapshotInfo,
} from "./dash.js";

const link = (href, text) => el("a", { href }, text ?? href);

function snapshotBlock(info) {
  const m = info.meta;
  const total = info.files.reduce((s, f) => s + Number(f.bytes), 0);
  const columns = [
    { key: "file", label: "File", title: "Path of the file beside the page" },
    { key: "bytes", label: "Bytes", num: true, fmt: (x) => fmt.int(Number(x)), sortValue: (r) => Number(r.bytes) },
    { key: "rows", label: "Rows", num: true, fmt: (x) => (x === "" ? "" : fmt.int(Number(x))), sortValue: (r) => (r.rows === "" ? null : Number(r.rows)) },
    { key: "sha256", label: "SHA-256", term: "checksum", title: "Checksum of the file; the first characters are shown", cell: (r) => el("code", { title: r.sha256 }, r.sha256.slice(0, 12)), sortValue: (r) => r.sha256 },
    { key: "source", label: "Source", title: "The hosted file this one was made from" },
  ];
  return el("div", {},
    el("h2", {}, "Data snapshot"),
    el("p", { class: "prose" }, "The charts on this page read a snapshot of the hosted tables, taken at one moment and published beside the page. The live dashboard reads the hosted tables directly, so it can be newer."),
    keyValue([
      ["Snapshot taken", m.taken_utc],
      ["Source dataset", el("span", {}, link(HF_PAGE, HF_REPO), m.hub_commit ? ` at commit ${m.hub_commit.slice(0, 12)}` : " (the commit could not be read when the snapshot was taken)")],
      ["Files", `${fmt.int(info.files.length)}, ${fmt.int(total)} bytes in all`],
      ["Light curves", `${m.bin_minutes}-minute bin means of ${fmt.int(m.n_stars_lc)} stars, not single cadences`],
    ]),
    el("details", {}, el("summary", {}, "Files in the snapshot"), dataTable(columns, info.files, { sortKey: "file", label: "snapshot files" })));
}

// Fill `host` (an element that exists in the page) with the Details content.
// `builtWith` names what built the page. Returns a hidden node (a Quarto OJS cell
// shows its value; a hidden node shows nothing).
export function renderDetails(host, { builtWith }) {
  host.replaceChildren(
    el("h2", { class: "sr-only" }, "Data origin and versions"),
    keyValue([
      ["Mission data", el("span", {}, gl("tess", "TESS"), " (Transiting Exoplanet Survey Satellite), Quick-Look Pipeline (", gl("qlp", "QLP"), ") light curves from ", gl("mast", "MAST"), " (Mikulski Archive for Space Telescopes)")],
      [gl("sector", "Sector"), String(sector)],
      ["Data DOI", link(`https://doi.org/${DATA_ORIGIN.doi}`, DATA_ORIGIN.doi)],
      ["QLP light curves", link(DATA_ORIGIN.mast)],
      ["Target list", link(DATA_ORIGIN.targetList)],
      [gl("hugging-face", "Hosted dataset"), link(HF_PAGE, HF_REPO)],
      [gl("duckdb", "duckdb-wasm"), VERSIONS.duckdbWasm],
      ["Observable Plot", VERSIONS.plot],
      ["Built with", builtWith],
      ["Licence", "Public data from NASA's MAST; this derived prototype adds no restriction. Follow the citation request on the MAST page."],
    ]));
  snapshotInfo().then((info) => { if (info) host.append(snapshotBlock(info)); })
    .catch((err) => { console.error(err); host.append(el("div", { class: "error", role: "alert" }, `The snapshot description could not be read: ${err.message}`)); });
  return el("span", { hidden: true });
}
