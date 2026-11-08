# The Amendment 4 probe of plans/0022-flipped-tail.md ("Amendment 4 probe"): at most 5 SkyBoT requests that ask
# whether the service accepts a position-error filter of 300 arcseconds and whether it ever returns an object with
# an error above 120. The design, the rule for the fifth request and the outcomes were committed before this ran.
#
# Requests: SkyBoT only, at most ft_probe$n_requests_max (5), counted in code and logged under the probe's cache
# directory (gitignored; the log is read back, so the count can never exceed the cap; a real run refuses to start over
# an earlier real run: fp_guard_fresh()), at
# most one per second. No JPL request, no other host. Every raw body and HTTP status is saved, failures included.
# Reads the cached Amendment 4 responses (data/ephemeris/a4/tess/) to choose the two windows by the rule of the plan.
# Writes plans/flipped_tail_a4_probe_requests.csv and plans/flipped_tail_a4_probe_decision.csv.
#
# Usage: Rscript --vanilla scripts/archive/amendment4_probe.R                  (the real run)
#        Rscript --vanilla scripts/archive/amendment4_probe.R --dry            (offline: a stub fetch, files under data/ephemeris/a4_probe_dry/)
#        Rscript --vanilla scripts/archive/amendment4_probe.R --dry --stub=works|reject|noeffect   (what the stub answers)
# Exit: 0 outcome ACCEPTED-AND-WORKS or ACCEPTED-NO-EFFECT or REJECTED, 3 INDETERMINATE.
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(dirname(normalizePath(this_file)))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
args <- commandArgs(trailingOnly = TRUE)
DRY <- "--dry" %in% args
STUB <- sub("^--stub=", "", grep("^--stub=", args, value = TRUE))
if (length(STUB) != 1L) STUB <- "noeffect"
msg <- function(...) message("PROGRESS: ", ...)

P <- CONFIG_FLIPPED_TAIL
SV <- P$ft_service
PR <- P$ft_probe
A4 <- P$ft_a4
FL <- P$ft_files
cache_old <- file.path(FL$cache_a4, "tess")
cache_dir <- if (DRY) paste0(FL$cache_probe, "_dry") else FL$cache_probe
out_dir <- if (DRY) file.path(cache_dir, "out") else FL$plans_dir
if (DRY) unlink(cache_dir, recursive = TRUE)
# a real run over an earlier real run would resend requests or overwrite their saved status and the plans/ CSVs
if (!DRY) fp_guard_fresh(cache_dir, file.path(cache_dir, "requests.csv"))
dir.create(cache_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
read_body <- function(path) if (file.size(path) == 0L) "" else paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
stopifnot(dir.exists(cache_old))

# ---- the two windows, by the rule of the plan, from the cached answers of Amendment 4 ---------------------------
aw <- utils::read.csv(file.path(FL$plans_dir, "flipped_tail_a4_windows.csv"), stringsAsFactors = FALSE)
aw <- aw[aw$answered %in% TRUE, ]
aw <- aw[order(aw$tic_id), ]
find_old <- function(i) {
  f <- list.files(cache_old, pattern = sprintf("^%s_%.0f_.*[.]json$", tolower(aw$condition[i]), aw$tic_id[i]), full.names = TRUE)
  if (length(f) != 1L) stop("expected one cached Amendment 4 response for tic ", aw$tic_id[i], ", found ", length(f))
  f
}
old_path <- vapply(seq_len(nrow(aw)), find_old, character(1))
old_obj <- lapply(old_path, function(p) sb_parse_response(read_body(p)))
stopifnot(all(vapply(old_obj, function(o) isTRUE(o$ok), logical(1))))
win <- tibble::tibble(tic_id = aw$tic_id, ra = aw$ra, dec = aw$dec, jd = aw$jd, n_response = vapply(old_obj, function(o) nrow(o$objects), integer(1)))
pick <- fp_pick_windows(win, lapply(old_obj, function(o) o$objects$err_arcsec), PR$filter_tight_arcsec)
if (is.na(pick$x) || is.na(pick$y)) stop("the rule found no window X or no window Y")
x <- win[pick$x, ]
y <- win[pick$y, ]
msg("X: tic ", x$tic_id, ", ", x$n_response, " objects; Y: tic ", y$tic_id)
cached_body <- function(w) read_body(old_path[match(w$tic_id, aw$tic_id)])

# ---- the fetch ---------------------------------------------------------------------------------------------------
dry_fetch <- function() {
  # offline stand-in: the cached body of the window nearest the position; the tight filter drops objects above it
  function(url) {
    num <- function(key) as.numeric(sub(sprintf(".*-%s=([^&]+).*", key), "\\1", url))
    flt <- num("filter")
    if (STUB == "reject" && flt == A4$filter_arcsec) {
      return(list(status = SV$http_ok, body = '{"flag":-1,"message":"The value of the parameter -filter is not valid"}'))
    }
    i <- which.min(abs(win$ra - num("ra")) + abs(win$dec - num("dec")))
    objs <- jsonlite::fromJSON(read_body(old_path[i]), simplifyVector = FALSE)
    objs <- Filter(function(o) is.na(o$`Err (arcsec)`) || o$`Err (arcsec)` <= flt, objs)
    if (STUB == "works" && flt > SV$pos_err_filter_arcsec) {
      objs[[length(objs) + 1L]] <- list(Num = "", Name = "Dry poor orbit", `RA (hms)` = "05 36 06.0", `DEC (dms)` = "+16 32 39.0",
                                        Class = "MB>Middle", `VMag (mag)` = 15, `Err (arcsec)` = SV$pos_err_filter_arcsec + 80,
                                        `dRA (arcsec/h)` = 1, `dDEC (arcsec/h)` = 1)
    }
    list(status = SV$http_ok, body = as.character(jsonlite::toJSON(objs, auto_unbox = TRUE)))
  }
}
raw_fetch <- if (DRY) dry_fetch() else sb_make_fetch(SV$connect_timeout_s, SV$timeout_s, SV$user_agent)
b <- ab_budget(PR$n_requests_max, log = file.path(cache_dir, "requests.csv"))
bf <- ab_budgeted_fetch(raw_fetch, b, min_gap = if (DRY) 0 else SV$min_gap_s, sleep_fn = if (DRY) function(s) NULL else Sys.sleep)
msg("budget at start: ", ab_budget_used(b), " of ", PR$n_requests_max, if (DRY) " (DRY RUN: stub fetch, no network)" else "")

url_of <- function(r) {
  sb_request_url(r$jd, r$ra, r$dec, radius = r$radius, observer = SV$observer, base = SV$skybot_url, filter = r$filter,
                 obj_filter = SV$obj_filter, refsys = SV$refsys, from = SV$from)
}
# one request, made once; the raw body and the status are written before anything is parsed
do_request <- function(r) {
  url <- url_of(r)
  res <- if (ab_budget_exhausted(b)) {
    list(status = NA_integer_, body = NA_character_, error = "not requested: the budget is spent")
  } else {
    tryCatch({
      v <- bf(url)
      list(status = as.integer(v$status), body = v$body, error = "")
    }, error = function(e) list(status = NA_integer_, body = NA_character_, error = conditionMessage(e)))
  }
  stem <- file.path(cache_dir, r$label)
  if (!is.na(res$body)) writeLines(res$body, paste0(stem, ".body.txt"), useBytes = TRUE)
  writeLines(as.character(res$status), paste0(stem, ".status.txt"))
  if (nzchar(res$error)) writeLines(res$error, paste0(stem, ".error.txt"))
  cl <- fp_classify(res$status, res$body, res$error, SV, SV$note_max_chars)
  tibble::tibble(label = r$label, window = r$window, tic_id = r$tic_id, jd = r$jd, ra = r$ra, dec = r$dec, filter = r$filter,
                 radius = r$radius, url = url, http_status = res$status, usable = cl$usable, filter_error = cl$filter_error,
                 n_objects = cl$n_objects, max_err = cl$max_err, message = cl$message, body = res$body)
}

plan <- fp_plan(x, y, PR, A4$filter_arcsec, SV$cone_radius_arcsec)
done <- lapply(seq_len(nrow(plan)), function(i) do_request(plan[i, ]))
res4 <- dplyr::bind_rows(done)
p5 <- fp_fifth(plan, res4$usable, x, PR)
res <- dplyr::bind_rows(res4, do_request(p5))
stopifnot(ab_budget_used(b) <= PR$n_requests_max)
msg("requests made: ", ab_budget_used(b), " of ", PR$n_requests_max)

# ---- the outcome and what is reported next to it ------------------------------------------------------------------
oc <- fp_outcome(res, A4$filter_arcsec, SV$pos_err_filter_arcsec)
old_of <- function(w) sb_parse_response(cached_body(w))$objects
same_as_cached <- vapply(seq_len(nrow(res)), function(i) {
  w <- if (res$window[i] == "X") x else y
  isTRUE(res$usable[i]) && identical(res$radius[i], SV$cone_radius_arcsec) && fp_same_objects(cached_body(w), res$body[i])
}, logical(1))
res$same_objects_as_cached <- ifelse(res$radius == SV$cone_radius_arcsec & res$filter == A4$filter_arcsec, same_as_cached, NA)
p2 <- res[res$label == "P2", ]
p3 <- res[res$label == "P3", ]
live <- if (nrow(p3) == 1L && nrow(p2) == 1L) {
  # P3 is compared with P2 (same window, the looser filter, made in this probe), not with the cached body
  p2_obj <- if (isTRUE(p2$usable)) sb_parse_response(p2$body)$objects else old_of(y)[0, ]
  fp_liveness(p2_obj, if (isTRUE(p3$usable)) sb_parse_response(p3$body)$objects else p2_obj[0, ], PR$filter_tight_arcsec, p3$usable, p2$usable)
} else {
  NA
}
decision <- tibble::tibble(
  outcome = oc$outcome, why = oc$why, requests_made = ab_budget_used(b), request_cap = PR$n_requests_max,
  p3_filter_live = live, window_x_tic = x$tic_id, window_y_tic = y$tic_id, fifth_request = p5$label,
  fifth_is = if (identical(p5$filter, PR$filter_large_arcsec)) "very large filter" else "repeat of the first failure",
  failed_first_200 = if (all(res$usable)) "" else paste(res$label[!res$usable], substr(paste0("HTTP ", res$http_status[!res$usable], ": ", res$message[!res$usable]), 1L, SV$note_max_chars), sep = " = ", collapse = " | "))
utils::write.csv(dplyr::select(res, -body), file.path(out_dir, "flipped_tail_a4_probe_requests.csv"), row.names = FALSE, na = "")
utils::write.csv(decision, file.path(out_dir, "flipped_tail_a4_probe_decision.csv"), row.names = FALSE, na = "")
print(as.data.frame(dplyr::select(res, label, window, filter, radius, http_status, usable, filter_error, n_objects, max_err)))
print(as.data.frame(decision))
quit(status = if (identical(oc$outcome, "INDETERMINATE")) 3L else 0L)
