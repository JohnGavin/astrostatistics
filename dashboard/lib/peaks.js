// The Predictions page's peak chart, as data: pure functions with no DOM and no network, so
// tests/testthat/test-dashboard-peaks.R runs them in node. Every number returned is computed from the
// exported tables (forecasts, forecast_components, observations); the only constants here are the unit
// conversions and the drawing sizes, each marked. A forecast of ours is a mixture, so it is returned as
// one row per component (kind "peak"), never as one interval.

export const HOURS_PER_DAY = 24;        // unit: days to hours
export const PERCENT = 100;             // unit: a share to a percentage

// drawing sizes (not data): the radius in pixels of a peak is MIN_R at weight zero and MAX_R at weight one
export const MIN_R = 3.5;               // design: pixels
export const MAX_R = 9;                 // design: pixels
export const MIN_OPACITY = 0.3;         // design: share
export const SIG_DIGITS = 2;            // design: significant digits of a weight label
export const LABEL_MIN_SHARE = 0.01;    // design: a peak lighter than this is labelled in its tooltip only, so labels do not overprint
export const LABEL_MIN_WIDTH_PX = 600;  // design: below this chart width the weight labels are left to the tooltip (they would overprint)
export const NOTE_SHARE = 0.45;         // design: the share of the chart width a lane note may use before it wraps
export const BAR_WIDTH = 6;             // design: pixels
export const POINT_R = 4.5;             // design: pixels, a pre-registered, ExoFOP or observed time (a single value, not a weighted peak)

const hours = (days) => days * HOURS_PER_DAY;
const radius = (w) => MIN_R + (MAX_R - MIN_R) * Math.sqrt(Math.max(0, Math.min(1, w)));
const opacity = (w) => MIN_OPACITY + (1 - MIN_OPACITY) * Math.max(0, Math.min(1, w));

// "42%", "5.3%", "0.10%": two significant digits, so a small weight is not rounded to nothing
export function weightLabel(w) {
  return Number.isFinite(w) ? `${(w * PERCENT).toPrecision(SIG_DIGITS)}%` : "";
}

// The components of one forecast kept by the weight cut: the cut travels with each row (`weight_cut`).
export function keptComponents(components) {
  return components.filter((c) => Number.isFinite(c.weight) && c.weight >= c.weight_cut);
}

// Everything the chart and its table draw.
//   forecasts   rows of the forecasts table for the forward examples (signal A's, and signal B's when present)
//   components  rows of the forecast_components table
//   observations rows of the observations table
// Returns { panels, marks }: `panels` the panel keys in order (one per signal and cycle), `marks` one row per thing drawn:
//   panel, signal, cycle, lane, source, kind ("peak" | "point" | "time" | "observed" | "note"), alias, weight, x, lo, hi
//   (hours from the panel's reference: our heaviest component's mean, else the pre-registered time), mean (BTJD), mean_utc,
//   sd_h (hours), label, text, radius, opacity.
export function peakMarks({ forecasts, components, observations = [] }) {
  const groups = new Map();                                    // example|signal -> rows
  for (const f of forecasts) {
    const key = `${f.example}\u0000${f.signal}`;
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(f);
  }
  const panels = [];
  const marks = [];
  for (const rows of groups.values()) {
    const { example, signal } = rows[0];
    const cycles = [...new Set(rows.map((r) => r.cycle))].sort((a, b) => a - b);
    for (const cycle of cycles) {
      const panel = `${signal} ${cycle}`;
      const here = rows.filter((r) => r.cycle === cycle);
      const comps = (source) => keptComponents(components.filter((c) => c.example === example && c.cycle === cycle && c.source === source))
        .sort((a, b) => a.alias - b.alias);
      const ours = comps("ours");
      const heaviest = ours.length ? ours.reduce((a, b) => (b.weight > a.weight ? b : a)) : null;
      const pre = here.find((r) => r.source === "prereg");
      const ref = heaviest ? heaviest.mean : pre ? pre.median : here[0].median;
      panels.push(panel);
      const base = { panel, signal, cycle };
      for (const c of ours) {
        marks.push({ ...base, lane: "ours", source: "ours", kind: "peak", alias: c.alias, weight: c.weight, mean: c.mean, mean_utc: c.mean_utc,
          x: hours(c.mean - ref), lo: hours(c.mean - c.sd - ref), hi: hours(c.mean + c.sd - ref), sd_h: hours(c.sd),
          weight_text: weightLabel(c.weight), label: c.weight >= LABEL_MIN_SHARE ? weightLabel(c.weight) : "", radius: radius(c.weight), opacity: opacity(c.weight) });
      }
      for (const source of ["prereg", "exofop"]) {
        const row = here.find((r) => r.source === source);
        if (!row) continue;
        const own = comps(source)[0];
        if (own) {
          marks.push({ ...base, lane: source, source, kind: "point", alias: own.alias, weight: own.weight, mean: own.mean, mean_utc: own.mean_utc,
            x: hours(own.mean - ref), lo: hours(own.mean - own.sd - ref), hi: hours(own.mean + own.sd - ref), sd_h: hours(own.sd),
            label: "", radius: POINT_R, opacity: 1 });
        } else {
          marks.push({ ...base, lane: source, source, kind: "time", alias: null, weight: null, mean: row.median, mean_utc: row.median_utc,
            x: hours(row.median - ref), lo: null, hi: null, sd_h: null, label: "", radius: POINT_R, opacity: 1 });
        }
      }
      const note = here.find((r) => r.source === "prereg" && r.ours_label);
      if (note && !ours.length) {
        marks.push({ ...base, lane: "ours", source: "ours", kind: "note", alias: null, weight: null, mean: null, mean_utc: "",
          x: null, lo: null, hi: null, sd_h: null, label: "", text: note.ours_label, radius: 0, opacity: 1 });
      }
      for (const o of observations.filter((r) => r.example === example && r.cycle === cycle && r.kind === "transit")) {
        marks.push({ ...base, lane: "observed", source: "observed", kind: "observed", alias: null, weight: null, mean: o.t_obs, mean_utc: o.t_obs_utc,
          x: hours(o.t_obs - ref), lo: hours(o.t_obs - o.sigma_obs - ref), hi: hours(o.t_obs + o.sigma_obs - ref), sd_h: hours(o.sigma_obs),
          label: "", radius: POINT_R, opacity: 1 });
      }
    }
  }
  return { panels, marks };
}

// One line for a forecast row: its kept components as "weight at mean UTC", heaviest first ("" when it has none).
export function peakSummary(components, row) {
  return keptComponents(components.filter((c) => c.example === row.example && c.cycle === row.cycle && c.source === row.source))
    .sort((a, b) => b.weight - a.weight)
    .map((c) => `${weightLabel(c.weight)} at ${c.mean_utc}`).join("; ");
}
