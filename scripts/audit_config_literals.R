# Audit: literals outside config.R that copy a config value (one home per value).
#
# Every scalar number or string of CONFIG and the other CONFIG_* lists is a "home". A literal in R/, scripts/
# (incl. archive), _targets.R, dashboard/*.qmd or dashboard/lib/*.js is a suspect when it equals a home's value
# AND sits in a context that plausibly means the same parameter:
#   - number: the line also contains a word (4+ letters) of the config key's name, e.g. "disk" or "floor" for
#     disk_hard_floor_gib; 0, 1, 2 and 100 are ignored;
#     Words that occur in the names of more than 3 config keys ("period", "sector", ...) are not used;
#   - string: 6+ characters long and path, URL or id like (contains one of / . : -); no context test.
# tests/ is not scanned: tests pass explicit fixture values on purpose.
# A suspect that was judged not a copy is listed in plans/config_literal_allow.csv (file, value, config_key,
# reason); every entry needs a reason.
#
# Output: plans/config_literal_audit.csv (file, line, value, config_key, context), suspects only.
# Exit: 0 no suspects, 1 suspects found, 3 could not decide (config.R or a scanned file unreadable).
# Run from the project root:  Rscript scripts/audit_config_literals.R

root <- normalizePath(if (file.exists("config.R")) "." else Sys.getenv("ASTRO_ROOT", "."), mustWork = FALSE)
fail3 <- function(msg) {
  cat("INDETERMINATE:", msg, "\n")
  quit(status = 3L)
}

env <- new.env()
ok <- tryCatch({
  sys.source(file.path(root, "config.R"), envir = env)
  TRUE
}, error = function(e) {
  cat("config.R failed:", conditionMessage(e), "\n")
  FALSE
})
if (!ok) fail3("config.R could not be sourced")

homes <- c("CONFIG", grep("^CONFIG_", ls(env), value = TRUE), "INSPECT")
homes <- homes[vapply(homes, function(n) exists(n, envir = env) && is.list(get(n, envir = env)), logical(1))]
rows <- list()
walk <- function(x, path, home) {
  if (is.list(x)) {
    for (n in names(x)) walk(x[[n]], c(path, n), home)
  } else if ((is.numeric(x) || is.character(x)) && length(x) >= 1L && length(x) <= 20L) {
    for (k in seq_along(x)) {
      rows[[length(rows) + 1L]] <<- data.frame(
        key = paste(path, collapse = "."), leaf = path[length(path)], home = home,
        text = as.character(x[[k]]), is_number = is.numeric(x), stringsAsFactors = FALSE)
    }
  }
}
for (h in homes) walk(get(h, envir = env), character(), h)
leaves <- do.call(rbind, rows)
leaves <- leaves[!duplicated(leaves[c("key", "text")]), ]
leaves$num <- ifelse(leaves$is_number, suppressWarnings(as.numeric(leaves$text)), NA_real_)
leaves <- leaves[!(leaves$is_number & (is.na(leaves$num) | leaves$num %in% c(0, 1, 2, 100))), ]
# strings: only path, URL or id like values; plain words ("sector", "period") are column and stage names
leaves <- leaves[leaves$is_number | (nchar(leaves$text) >= 6L & grepl("[/.:-]", leaves$text)), ]
if (nrow(leaves) < 50L) fail3(sprintf("only %d scalar config values found; config.R was not read as expected", nrow(leaves)))

words_of <- function(key) {
  w <- unique(unlist(strsplit(tolower(key), "[^a-z]+")))
  w[nchar(w) >= 4L]
}
leaves$words <- lapply(leaves$leaf, words_of)
# a word in the names of many config keys ("period", "sector", ...) does not say which one is meant
word_freq <- table(unlist(lapply(unique(leaves$key), words_of)))
leaves$words <- lapply(leaves$words, function(w) w[word_freq[w] <= 3L])

files <- c(
  list.files(file.path(root, "R"), pattern = "\\.R$", full.names = TRUE),
  list.files(file.path(root, "scripts"), pattern = "\\.R$", full.names = TRUE, recursive = TRUE),
  file.path(root, "_targets.R"),
  list.files(file.path(root, "dashboard"), pattern = "\\.qmd$", full.names = TRUE),
  list.files(file.path(root, "dashboard", "lib"), pattern = "\\.js$", full.names = TRUE)
)
files <- files[file.exists(files) & basename(files) != "audit_config_literals.R"]
if (length(files) == 0L) fail3("no files to scan")

hits <- list()
add <- function(file, line, value, key, ctx) {
  hits[[length(hits) + 1L]] <<- data.frame(
    file = sub(paste0("^", root, "/"), "", file), line = line, value = value, config_key = key,
    context = trimws(substr(ctx, 1L, 160L)), stringsAsFactors = FALSE)
}
num_match <- function(v) leaves[leaves$is_number & leaves$num %in% v, , drop = FALSE]
has_word <- function(ctx, words) any(vapply(words, function(w) grepl(w, tolower(ctx), fixed = TRUE), logical(1)))

for (f in files) {
  lines <- tryCatch(readLines(f, warn = FALSE), error = function(e) NULL)
  if (is.null(lines)) fail3(paste("cannot read", f))
  if (grepl("\\.R$", f)) {
    pd <- tryCatch(utils::getParseData(parse(f, keep.source = TRUE)), error = function(e) NULL)
    if (is.null(pd)) fail3(paste("cannot parse", f))
    pd <- pd[pd$terminal & pd$token %in% c("NUM_CONST", "STR_CONST"), ]
    for (i in seq_len(nrow(pd))) {
      ctx <- lines[pd$line1[i]]
      if (pd$token[i] == "NUM_CONST") {
        v <- suppressWarnings(as.numeric(sub("L$", "", pd$text[i])))
        if (!is.finite(v)) next
        m <- num_match(v)
        for (k in seq_len(nrow(m))) if (has_word(ctx, m$words[[k]])) add(f, pd$line1[i], pd$text[i], m$key[k], ctx)
      } else {
        s <- tryCatch(as.character(eval(parse(text = pd$text[i]))), error = function(e) NA_character_)
        if (is.na(s)) next
        m <- leaves[!leaves$is_number & leaves$text == s, , drop = FALSE]
        for (k in seq_len(nrow(m))) add(f, pd$line1[i], s, m$key[k], ctx)
      }
    }
  } else {
    for (ln in seq_along(lines)) {
      ctx <- lines[ln]
      toks <- regmatches(ctx, gregexpr("(?<![A-Za-z0-9_.])[0-9]+(\\.[0-9]+)?(?![A-Za-z0-9_])", ctx, perl = TRUE))[[1]]
      for (t in unique(toks)) {
        m <- num_match(as.numeric(t))
        for (k in seq_len(nrow(m))) if (has_word(ctx, m$words[[k]])) add(f, ln, t, m$key[k], ctx)
      }
      for (k in which(!leaves$is_number)) {
        if (grepl(leaves$text[k], ctx, fixed = TRUE)) add(f, ln, leaves$text[k], leaves$key[k], ctx)
      }
    }
  }
}

out <- if (length(hits) == 0L) {
  data.frame(file = character(), line = integer(), value = character(), config_key = character(), context = character())
} else {
  unique(do.call(rbind, hits))
}

allow_file <- file.path(root, "plans", "config_literal_allow.csv")
if (file.exists(allow_file)) {
  al <- utils::read.csv(allow_file, stringsAsFactors = FALSE, colClasses = "character")
  if (!all(c("file", "value", "config_key", "reason") %in% names(al)) || any(!nzchar(trimws(al$reason)))) {
    fail3("plans/config_literal_allow.csv needs columns file, value, config_key, reason, and a reason in every row")
  }
  key <- function(d) paste(d$file, d$value, d$config_key, sep = "\r")
  out <- out[!(key(out) %in% key(al)), ]
}

out <- out[order(out$file, out$line), ]
utils::write.csv(out, file.path(root, "plans", "config_literal_audit.csv"), row.names = FALSE)
cat(sprintf("scanned %d files against %d config values: %d suspect(s)\n", length(files), nrow(leaves), nrow(out)))
if (nrow(out) > 0L) {
  cat(sprintf("%s:%d  %s  ~ %s\n", out$file, out$line, out$value, out$config_key), sep = "")
  quit(status = 1L)
}
quit(status = 0L)
