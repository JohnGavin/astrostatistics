# Build checks for the dashboard. Each check is a pure function over text, so
# tests can show it passes on good input and fails on a planted fault.
#   find_stacked_cards()      two cards one after the other (or one inside another)
#   find_typed_numbers_qmd()  a number typed into page prose
#   find_typed_numbers_js()   a number typed into a sentence in dashboard/lib/*.js
#   find_unpinned_cdn()       a CDN URL without an exact version
#   find_url_registered_tables()  a small table read through registerFileURL
#   find_external_hosts()     a script or stylesheet from a host that is not allowed
#   css_token_problems()      a colour outside the tokens, or a token with no dark value
#   css_type_scale_problems() a text size outside the type scale, or under 12 pt (16 px)
#   find_unlinked_labels()    a column head, chip or legend entry with no glossary term
#   find_interval_draw_js()   the peak chart drawing a forecast as one interval (a lo68/hi68/lo95/hi95 bar) instead of its peaks
#   find_literal_numbers_js() a number typed into dashboard/lib/peaks.js code (only 0, 1 and lines marked "unit:" or "design:" pass)
#   chart_sources()           the files that hold the charts: lib/charts.js and the charts-*.js modules it imports
#                             (js_module_closure() follows the imports); every reader of the chart code asks it
# check_dashboard() runs them over a dashboard directory and its rendered site.

# ---- stacked cards ------------------------------------------------------------------------
# A card is an element with class "card". Cards stacked directly after one
# another (nothing but whitespace and tags between them) or nested are the
# "two stacked cards" the design forbids: cards are tabsets, one chart per tab.
find_stacked_cards <- function(html) {
  html <- paste(html, collapse = "\n")
  # blank out what is not markup, keeping positions
  blank <- function(pattern) {
    m <- gregexpr(pattern, html, perl = TRUE)[[1]]
    if (m[1] == -1L) {
      return(invisible())
    }
    for (k in seq_along(m)) {
      len <- attr(m, "match.length")[k]
      substr(html, m[k], m[k] + len - 1L) <<- strrep(" ", len)
    }
  }
  blank("(?s)<script\\b.*?</script>")
  blank("(?s)<style\\b.*?</style>")
  blank("(?s)<!--.*?-->")

  tag_re <- "<(/?)(div|section|article|aside|details|main|figure|header|footer|nav)\\b[^>]*>"
  m <- gregexpr(tag_re, html, perl = TRUE)[[1]]
  none <- data.frame(kind = character(), at = integer(), stringsAsFactors = FALSE)
  if (m[1] == -1L) {
    return(none)
  }
  starts <- as.integer(m)
  lens <- attr(m, "match.length")
  tags <- substring(html, starts, starts + lens - 1L)
  closing <- startsWith(tags, "</")
  name <- tolower(sub("^</?([a-zA-Z0-9]+).*$", "\\1", tags))
  is_card <- !closing & vapply(tags, function(t) {
    cl <- sub('^.*\\bclass\\s*=\\s*"([^"]*)".*$', "\\1", t, perl = TRUE)
    grepl("\\bclass\\s*=", t) && "card" %in% strsplit(cl, "\\s+")[[1]]
  }, logical(1), USE.NAMES = FALSE)

  stack <- list()
  cards <- list()
  for (i in seq_along(tags)) {
    if (!closing[i]) {
      stack[[length(stack) + 1L]] <- list(name = name[i], card = is_card[i],
                                          open_start = starts[i], open_end = starts[i] + lens[i] - 1L)
    } else {
      # pop to the matching open tag
      j <- length(stack)
      while (j > 0L && !identical(stack[[j]]$name, name[i])) j <- j - 1L
      if (j == 0L) next
      el <- stack[[j]]
      stack <- stack[seq_len(j - 1L)]
      if (el$card) {
        cards[[length(cards) + 1L]] <- c(el$open_start, el$open_end, starts[i], starts[i] + lens[i] - 1L)
      }
    }
  }
  if (length(cards) < 2L) {
    return(none)
  }
  cards <- cards[order(vapply(cards, `[`, numeric(1), 1L))]
  out <- none
  for (i in 2:length(cards)) {
    prev <- cards[[i - 1L]]
    cur <- cards[[i]]
    if (cur[1] < prev[3]) {
      out[nrow(out) + 1L, ] <- list("nested", as.integer(cur[1]))
    } else {
      gap <- substr(html, prev[4] + 1L, cur[1] - 1L)
      has_block <- grepl("<(h[1-6]|p)\\b", gap, perl = TRUE)
      text <- trimws(gsub("<[^>]*>", "", gap))
      if (!has_block && !nzchar(text)) {
        out[nrow(out) + 1L, ] <- list("stacked", as.integer(cur[1]))
      }
    }
  }
  out
}

# ---- numbers typed into prose -------------------------------------------------------------
# One home per value: a number a reader sees must be computed from the data (or
# from the constant that owns it), never typed into a sentence. `allow` lists
# the exceptions; every row needs a reason.
no_allow <- function() data.frame(pattern = character(), reason = character(), stringsAsFactors = FALSE)

check_allow <- function(allow) {
  if (!all(c("pattern", "reason") %in% names(allow)) || any(!nzchar(trimws(allow$reason)))) {
    cli::cli_abort(c("x" = "Every allow-list entry needs a pattern and a reason."))
  }
  invisible(allow)
}

apply_allow <- function(hits, allow) {
  check_allow(allow)
  if (nrow(hits) == 0 || nrow(allow) == 0) {
    return(hits)
  }
  keep <- vapply(hits$text, function(t) !any(vapply(allow$pattern, grepl, logical(1), x = t)), logical(1))
  hits[keep, , drop = FALSE]
}

# Text a reader sees in a .qmd: prose and the text of raw HTML blocks. Code
# chunks (ojs, r), the YAML header, inline code and link targets are dropped.
# Returns data.frame(line, text), one row per non-empty visible line.
qmd_visible_text <- function(lines) {
  n <- length(lines)
  keep <- rep(TRUE, n)
  # YAML header
  if (n > 0 && identical(trimws(lines[1]), "---")) {
    close <- which(trimws(lines[-1]) == "---")[1]
    if (!is.na(close)) keep[seq_len(close + 1L)] <- FALSE
  }
  in_fence <- FALSE
  fence_visible <- FALSE
  in_script <- FALSE
  for (i in seq_len(n)) {
    if (!keep[i]) next
    if (grepl("^```", lines[i])) {
      if (!in_fence) {
        in_fence <- TRUE
        fence_visible <- grepl("^```\\s*\\{=html\\}", lines[i])
      } else {
        in_fence <- FALSE
        fence_visible <- FALSE
      }
      keep[i] <- FALSE
      next
    }
    if (in_fence && !fence_visible) keep[i] <- FALSE
  }
  txt <- lines
  txt[!keep] <- ""
  txt <- gsub("`[^`]*`", " ", txt)                         # inline code
  txt <- gsub("<code>.*?</code>", " ", txt, perl = TRUE)     # raw-HTML inline code
  txt <- gsub("\\]\\([^)]*\\)", "]", txt)                    # link targets
  txt <- gsub("https?://[^[:space:])\"'<>]+", " ", txt)      # bare urls
  txt <- gsub("<[^>]*>", " ", txt)                           # tags and their attributes
  txt <- gsub("&[a-z]+;", " ", txt)                          # entities
  data.frame(line = seq_len(n), text = trimws(txt), stringsAsFactors = FALSE)[nzchar(trimws(txt)), , drop = FALSE]
}

find_typed_numbers_qmd <- function(lines, allow = no_allow()) {
  vis <- qmd_visible_text(lines)
  hits <- vis[grepl("[0-9]", vis$text), , drop = FALSE]
  rownames(hits) <- NULL
  apply_allow(hits, allow)
}

# Sentences in JavaScript: string literals of three or more words. Template
# placeholders ${...} are removed first, so a number computed in code is fine
# and a number typed in the sentence is not.
find_typed_numbers_js <- function(lines, allow = no_allow()) {
  text <- paste(lines, collapse = "\n")
  text <- gsub("(?s)/\\*.*?\\*/", " ", text, perl = TRUE)
  text <- gsub("(?m)(?<![:\"'\\w])//.*$", " ", text, perl = TRUE)
  lit_re <- "`[^`]*`|\"(?:[^\"\\\\\\n]|\\\\.)*\"|'(?:[^'\\\\\\n]|\\\\.)*'"
  m <- gregexpr(lit_re, text, perl = TRUE)[[1]]
  empty <- data.frame(line = integer(), text = character(), stringsAsFactors = FALSE)
  if (m[1] == -1L) {
    return(empty)
  }
  lits <- regmatches(text, list(m))[[1]]
  starts <- as.integer(m)
  line_of <- vapply(starts, function(s) {
    pre <- substr(text, 1, s)
    1L + nchar(gsub("[^\n]", "", pre))
  }, integer(1))
  stripped <- gsub("\\$\\{[^}]*\\}", " ", lits)
  prose <- grepl("[A-Za-z]{3,}\\s+[A-Za-z]{2,}\\s+[A-Za-z]{2,}", stripped)
  hit <- prose & grepl("[0-9]", stripped)
  out <- data.frame(line = line_of[hit], text = stripped[hit], stringsAsFactors = FALSE)
  rownames(out) <- NULL
  apply_allow(out, allow)
}

# ---- glossary links -------------------------------------------------------------------------
# Every glossary term id a page or script links to: a literal glossary.html#term-<id>
# (qmd prose), a gl("<id>", ...) call or a `term: "<id>"` property (lib/*.js: chart captions, labels, the Details page).
find_glossary_term_refs <- function(lines) {
  text <- paste(lines, collapse = "\n")
  hrefs <- regmatches(text, gregexpr("glossary(_standalone)?\\.html#term-[a-z0-9-]+", text))[[1]]
  calls <- regmatches(text, gregexpr("(?<![A-Za-z0-9_.])gl\\(\\s*\"[^\"]*\"", text, perl = TRUE))[[1]]
  # a label's term as data: `term: "id"` (chips, column heads, legend entries, sentence parts)
  props <- regmatches(text, gregexpr("(?<![A-Za-z0-9_])term:\\s*\"[^\"]*\"", text, perl = TRUE))[[1]]
  c(sub("^.*#term-", "", hrefs), sub("^gl\\(\\s*\"(.*)\"$", "\\1", calls), sub("^term:\\s*\"(.*)\"$", "\\1", props))
}

# ---- every technical label is a glossary link ----------------------------------------------
# The labels a page shows are written in lib/*.js as objects (column heads, chips:
# `label:` beside `key:` or `value:`) and as legend entries (arrays that start with
# a mark shape). A label is linked when its object carries `term:` (or `parts:`, two
# terms in one label) and a legend entry when it has a fourth item, the term id. A
# label with neither must be in the allow list (glossary/label_allow.json), each
# with its reason. Returns data.frame(line, label); zero rows = every label linked.

# The allow list: a named character vector, label text -> reason.
read_label_allow <- function(path) {
  if (!file.exists(path)) {
    cli::cli_abort(c("x" = "The label allow list {.path {path}} does not exist."))
  }
  labels <- jsonlite::read_json(path)$labels
  reasons <- vapply(labels, function(r) if (is.character(r) && length(r) == 1L) trimws(r) else "", character(1))
  if (length(labels) == 0L || any(!nzchar(reasons))) {
    cli::cli_abort(c("x" = "Every label in {.path {path}} needs a reason."))
  }
  reasons
}

# `text` with every `{` and `}` that sits in a string, template literal, comment or
# regex literal replaced by a space (same length, so positions still line up). Tokens
# are found left to right in one pass, so a quote inside a comment, or a `//` inside a
# string, starts nothing. A `/` right after a word, `)` or `]` is a division, not a
# regex literal.
mask_js_braces <- function(text) {
  tok <- paste0(
    "(?s)(//[^\\n]*|/\\*.*?\\*/",
    "|\"(?:[^\"\\\\\\n]|\\\\.)*\"",
    "|'(?:[^'\\\\\\n]|\\\\.)*'",
    "|`(?:[^`\\\\]|\\\\.)*`",
    "|(?<![\\w)\\]/])/(?![/*])(?:\\\\.|\\[(?:\\\\.|[^\\]\\n])*\\]|[^/\\\\\\n\\[])+/[a-z]*)"
  )
  m <- gregexpr(tok, text, perl = TRUE)
  if (m[[1]][1] == -1L) {
    return(text)
  }
  regmatches(text, m) <- list(gsub("[{}]", " ", regmatches(text, m)[[1]]))
  text
}

# `lines` may be a whole file: an object written over several lines is read as one.
# The window of a label is its own object, from the `{` that encloses it to the
# matching `}`, so a `key:` or `term:` of the next object cannot count for it.
find_unlinked_labels <- function(lines, allow = character()) {
  hits <- list()
  add <- function(i, label) hits[[length(hits) + 1L]] <<- data.frame(line = i, label = label, stringsAsFactors = FALSE)
  allowed <- names(allow)
  text <- paste(lines, collapse = "\n")
  nl <- as.integer(gregexpr("\n", text, fixed = TRUE)[[1]])
  line_of <- function(pos) sum(nl > 0L & nl < pos) + 1L
  # the braces are counted on a copy in which strings, templates, comments and regex literals hold none
  bp <- as.integer(gregexpr("[{}]", mask_js_braces(text))[[1]])
  bp <- bp[bp > 0L]
  bch <- if (length(bp) > 0L) substring(text, bp, bp) else character()
  m <- gregexpr("label:\\s*(\"[^\"]*\"|`[^`]*`)", text, perl = TRUE)[[1]]
  if (m[1] != -1L) {
    starts <- as.integer(m)
    lens <- attr(m, "match.length")
    for (k in seq_along(starts)) {
      open <- NA_integer_
      before <- which(bp < starts[k])
      depth <- 0L
      for (j in rev(before)) {
        if (bch[j] == "}") {
          depth <- depth + 1L
        } else if (depth == 0L) {
          open <- bp[j]
          break
        } else {
          depth <- depth - 1L
        }
      }
      if (is.na(open)) {
        # no enclosing `{`: the label's own line is its window
        prev <- max(c(0L, nl[nl > 0L & nl < starts[k]]))
        nxt <- min(c(nchar(text) + 1L, nl[nl > starts[k]]))
        window <- substr(text, prev + 1L, nxt - 1L)
      } else {
        end <- nchar(text)
        depth <- 0L
        for (j in which(bp >= open)) {
          depth <- depth + if (bch[j] == "{") 1L else -1L
          if (depth <= 0L) {
            end <- bp[j]
            break
          }
        }
        window <- substr(text, open, end)
      }
      label <- sub("^label:\\s*[\"`](.*)[\"`]$", "\\1", substr(text, starts[k], starts[k] + lens[k] - 1L))
      shown <- grepl("(?<![A-Za-z])(key|value):", window, perl = TRUE)
      linked <- grepl("(?<![A-Za-z])(term|parts):", window, perl = TRUE)
      if (shown && !linked && !label %in% allowed) add(line_of(starts[k]), label)
    }
  }
  for (i in seq_along(lines)) {
    ln <- lines[i]
    # legend entries: ["circle" | "triangle", class, text, term?]
    e <- regmatches(ln, gregexpr("\\[\\s*\"(?:circle|triangle)\"\\s*,[^\\[\\]]*\\]", ln, perl = TRUE))[[1]]
    for (entry in e) {
      items <- trimws(strsplit(gsub("^\\[|\\]$", "", entry), ",")[[1]])
      if (length(items) >= 4L) next
      leg <- sub("^[\"`](.*)[\"`]$", "\\1", items[length(items)])
      if (!leg %in% allowed) add(i, leg)
    }
  }
  if (length(hits) == 0L) {
    return(data.frame(line = integer(), label = character(), stringsAsFactors = FALSE))
  }
  do.call(rbind, hits)
}

# ---- slow table reads -----------------------------------------------------------------------
# A small table read through registerFileURL costs a probe, the footer and the data
# (several round trips, one after another on a single connection); one whole-file
# fetch() plus registerFileBuffer costs one. Only the files named in `allowed` (the
# 10-minute cadences, read lazily for the days-of-data chip) may use registerFileURL.
# Returns the offending call texts.
find_url_registered_tables <- function(lines, allowed = "cadences_10min") {
  text <- paste(lines, collapse = "\n")
  text <- gsub("(?s)/\\*.*?\\*/", " ", text, perl = TRUE)
  text <- gsub("(?m)(?<![:\"'\\w])//.*$", " ", text, perl = TRUE)
  calls <- regmatches(text, gregexpr("registerFileURL\\s*\\([^;]*;", text, perl = TRUE))[[1]]
  calls[!vapply(calls, function(cl) any(vapply(allowed, grepl, logical(1), x = cl, fixed = TRUE)), logical(1))]
}

# ---- pinned CDN versions and allowed hosts ------------------------------------------------
# A CDN URL must carry an exact x.y.z version, or a ${VERSIONS.name} placeholder
# whose value is an exact version (checked by js_versions()).
find_unpinned_cdn <- function(text) {
  text <- paste(text, collapse = "\n")
  urls <- regmatches(text, gregexpr("cdn\\.jsdelivr\\.net/[A-Za-z0-9@._/+${}-]+", text, perl = TRUE))[[1]]
  ok <- grepl("@[0-9]+\\.[0-9]+\\.[0-9]+", urls) | grepl("@\\$\\{VERSIONS\\.[A-Za-z]+\\}", urls)
  urls[!ok]
}

# The VERSIONS object in lib/dash.js: name -> version string.
js_versions <- function(lines) {
  text <- paste(lines, collapse = "\n")
  m <- regmatches(text, regexpr("VERSIONS\\s*=\\s*\\{[^}]*\\}", text, perl = TRUE))
  if (length(m) == 0) {
    return(character())
  }
  pairs <- regmatches(m, gregexpr("[A-Za-z]+\\s*:\\s*\"[^\"]*\"", m))[[1]]
  stats::setNames(sub("^[A-Za-z]+\\s*:\\s*\"([^\"]*)\"$", "\\1", pairs),
                  sub("^([A-Za-z]+)\\s*:.*$", "\\1", pairs))
}

# Hosts of absolute URLs in <script src> and <link rel=stylesheet href>.
find_external_hosts <- function(html, script_hosts = "cdn.jsdelivr.net",
                                style_hosts = "fonts.googleapis.com") {
  html <- paste(html, collapse = "\n")
  host_of <- function(urls) sub("^https?://([^/:?#]+).*$", "\\1", urls)
  scripts <- regmatches(html, gregexpr("<script\\b[^>]*\\bsrc\\s*=\\s*\"https?://[^\"]+\"", html, perl = TRUE))[[1]]
  sh <- host_of(sub("^.*\\bsrc\\s*=\\s*\"([^\"]+)\".*$", "\\1", scripts))
  links <- regmatches(html, gregexpr("<link\\b[^>]*>", html, perl = TRUE))[[1]]
  links <- links[grepl("rel\\s*=\\s*\"stylesheet\"", links) & grepl("href\\s*=\\s*\"https?://", links)]
  lh <- host_of(sub("^.*\\bhref\\s*=\\s*\"([^\"]+)\".*$", "\\1", links))
  c(setdiff(unique(sh), script_hosts), setdiff(unique(lh), style_hosts))
}

# ---- every page reachable -----------------------------------------------------------------
# Rendered file names (x.qmd -> x.html) of the pages in `pages` (DASHBOARD_PAGES)
# that no <a href> in the nav HTML points to. A page the nav does not link is
# one a reader cannot find.
find_unlinked_pages <- function(nav_html, pages) {
  nav_html <- paste(nav_html, collapse = "\n")
  hrefs <- sub('^.*href\\s*=\\s*"([^"]+)".*$', "\\1",
               regmatches(nav_html, gregexpr('<a\\b[^>]*href\\s*=\\s*"[^"]+"', nav_html, perl = TRUE))[[1]])
  want <- sub("\\.qmd$", ".html", vapply(pages, function(p) p$file, character(1)))
  unname(want[!want %in% hrefs])
}

# ---- one type scale, no text under the floor ----------------------------------------------
# Every size is a --fs-* token on :root, evaluated at the default base (--fs-base,
# or `base_px`: the text-size buttons' smallest and largest base). A token under
# `min_px` (12 pt = 16 px), a token the check cannot read, a font-size that is
# not var(--fs-*) and a font shorthand that sets a size are each a problem. The
# floor itself is a max(16px, ...) in the token, so it holds at every base.
css_type_scale_problems <- function(css, min_px = 16, base_px = NULL) {
  css <- gsub("(?s)/\\*.*?\\*/", "", paste(css, collapse = "\n"), perl = TRUE)
  decl <- regmatches(css, gregexpr("(?<![-\\w])--fs-[a-z0-9-]+\\s*:\\s*[^;}]+", css, perl = TRUE))[[1]]
  name <- trimws(sub("\\s*:.*$", "", decl))
  value <- trimws(sub("^[^:]+:\\s*", "", decl))
  p <- character()
  at_base <- which(name == "--fs-base")
  base <- base_px
  if (is.null(base)) {
    base <- if (length(at_base) > 0 && grepl("^[0-9.]+px$", value[at_base[1]])) as.numeric(sub("px$", "", value[at_base[1]])) else NA_real_
  }
  if (is.na(base)) {
    return("--fs-base is missing or is not a px size: the scale cannot be evaluated")
  }
  px_of <- function(v) {
    m <- regmatches(v, regexec("^max\\(\\s*([0-9.]+)px\\s*,\\s*([0-9.]+)rem\\s*\\)$", v))[[1]]
    if (length(m) == 3L) return(max(as.numeric(m[2]), as.numeric(m[3]) * base))
    if (grepl("^[0-9.]+rem$", v)) return(as.numeric(sub("rem$", "", v)) * base)
    if (grepl("^[0-9.]+px$", v)) return(as.numeric(sub("px$", "", v)))
    NA_real_
  }
  tokens <- setdiff(unique(name), "--fs-base")
  for (t in tokens) {
    for (v in unique(value[name == t])) {
      px <- px_of(v)
      if (is.na(px)) {
        p <- c(p, sprintf("%s: %s is not a form the check can read (max(Npx, Xrem), Xrem or Npx)", t, v))
      } else if (px < min_px) {
        p <- c(p, sprintf("%s: %s is %.1f px at a %g px base, under the %g px floor", t, v, px, base, min_px))
      }
    }
  }
  sizes <- regmatches(css, gregexpr("(?<![-\\w])font-size\\s*:\\s*[^;}]+", css, perl = TRUE))[[1]]
  for (s in sizes) {
    v <- trimws(sub("^font-size\\s*:", "", s))
    ref <- regmatches(v, regexec("^var\\((--fs-[a-z0-9-]+)\\)$", v))[[1]]
    if (v == "inherit") next
    if (length(ref) == 2L) {
      if (!ref[2] %in% c(tokens, "--fs-base")) p <- c(p, sprintf("%s: no such token", gsub("\\s+", " ", s)))
    } else {
      p <- c(p, sprintf("%s: a size that is not a --fs-* token", gsub("\\s+", " ", s)))
    }
  }
  fonts <- regmatches(css, gregexpr("(?<![-\\w])font\\s*:\\s*[^;}]+", css, perl = TRUE))[[1]]
  for (f in fonts) {
    if (trimws(sub("^font\\s*:", "", f)) != "inherit") p <- c(p, sprintf("%s: the font shorthand sets a size", gsub("\\s+", " ", f)))
  }
  p
}

# ---- CSS tokens ---------------------------------------------------------------------------
# Every colour is a token on :root. Dark mode redefines the same tokens twice:
# under prefers-color-scheme (guarded by :root:not([data-theme="light"])) and
# under :root[data-theme="dark"].
css_block <- function(css, header) {
  start <- regexpr(header, css, fixed = TRUE)
  if (start[1] == -1L) {
    return(NA_character_)
  }
  depth <- 0L
  chars <- strsplit(substring(css, start[1]), "")[[1]]
  seen <- FALSE
  for (i in seq_along(chars)) {
    if (chars[i] == "{") {
      depth <- depth + 1L
      seen <- TRUE
    } else if (chars[i] == "}") {
      depth <- depth - 1L
      if (seen && depth == 0L) {
        return(paste(chars[seq_len(i)], collapse = ""))
      }
    }
  }
  NA_character_
}

css_tokens <- function(block) {
  m <- regmatches(block, gregexpr("--[a-z0-9-]+\\s*:\\s*[^;]+;", block))[[1]]
  stats::setNames(trimws(sub("^--[a-z0-9-]+\\s*:", "", sub(";$", "", m))),
                  sub("^(--[a-z0-9-]+)\\s*:.*$", "\\1", m))
}

css_token_problems <- function(css) {
  css <- paste(css, collapse = "\n")
  css <- gsub("(?s)/\\*.*?\\*/", "", css, perl = TRUE)
  p <- character()
  root <- css_block(css, ":root {")
  media <- css_block(css, "@media (prefers-color-scheme: dark)")
  forced <- css_block(css, ':root[data-theme="dark"] {')
  if (is.na(root)) p <- c(p, "no :root block")
  if (is.na(media)) {
    p <- c(p, "no prefers-color-scheme: dark block")
  } else if (!grepl(':root:not([data-theme="light"])', media, fixed = TRUE)) {
    p <- c(p, 'the dark media block is not guarded by :root:not([data-theme="light"])')
  }
  if (is.na(forced)) p <- c(p, ':root[data-theme="dark"] block is missing')
  if (length(p) > 0) {
    return(p)
  }
  is_colour <- function(v) grepl("^(#[0-9a-fA-F]{3,8}|rgba?\\()", v)
  tokens <- css_tokens(root)
  colour_tokens <- names(tokens)[is_colour(tokens)]
  for (nm in colour_tokens) {
    for (where in c("media", "forced")) {
      block <- if (where == "media") media else forced
      if (!nm %in% names(css_tokens(block))) {
        p <- c(p, sprintf("token %s has no dark value in the %s block", nm,
                          if (where == "media") "prefers-color-scheme" else "data-theme=dark"))
      }
    }
  }
  # the two dark blocks (the OS preference and the forced theme) must give every token the same value
  dark_media <- css_tokens(media)
  dark_forced <- css_tokens(forced)
  for (nm in union(names(dark_media), names(dark_forced))) {
    a <- unname(dark_media[nm])
    b <- unname(dark_forced[nm])
    if (is.na(a) || is.na(b) || !identical(a, b)) {
      p <- c(p, sprintf("token %s differs between the dark blocks: prefers-color-scheme %s, data-theme=dark %s",
                        nm, if (is.na(a)) "(absent)" else a, if (is.na(b)) "(absent)" else b))
    }
  }
  # no literal colour outside the token blocks
  rest <- css
  for (b in c(root, media, forced)) rest <- sub(b, "", rest, fixed = TRUE)
  lit <- regmatches(rest, gregexpr("#[0-9a-fA-F]{3,8}\\b|rgba?\\([^)]*\\)", rest))[[1]]
  if (length(lit) > 0) {
    p <- c(p, paste0("literal colour outside the tokens: ", paste(unique(lit), collapse = ", ")))
  }
  p
}

# ---- dark-mode text lightness -------------------------------------------------------------------
# The owner's floor for text in dark mode: every ink-scale token (--ink, --ink-2, --ink-3) of both dark blocks has
# an HSL lightness of at least this, so secondary text stays readable on the dark surface. One home.
DARK_INK_MIN_LIGHTNESS <- 0.85

# HSL lightness, (max + min) / 2 of the channels on 0..1, of a #rrggbb colour.
hex_lightness <- function(hex) {
  ch <- strtoi(substring(hex, c(2L, 4L, 6L), c(3L, 5L, 7L)), 16L) / 255
  (max(ch) + min(ch)) / 2
}

css_dark_ink_problems <- function(css, floor = DARK_INK_MIN_LIGHTNESS) {
  css <- gsub("(?s)/\\*.*?\\*/", "", paste(css, collapse = "\n"), perl = TRUE)
  p <- character()
  for (header in c("@media (prefers-color-scheme: dark)", ':root[data-theme="dark"] {')) {
    block <- css_block(css, header)
    if (is.na(block)) {
      p <- c(p, sprintf("no %s block: the dark ink floor cannot be checked", header))
      next
    }
    tok <- css_tokens(block)
    ink <- tok[grepl("^--ink(-[0-9]+)?$", names(tok))]
    if (length(ink) == 0L) p <- c(p, sprintf("the %s block has no --ink tokens", header))
    for (nm in names(ink)) {
      v <- unname(ink[[nm]])
      if (!grepl("^#[0-9a-fA-F]{6}$", v)) {
        p <- c(p, sprintf("%s: %s is not a #rrggbb colour the check can read (%s)", nm, v, header))
      } else if (hex_lightness(v) < floor) {
        p <- c(p, sprintf("%s: %s has lightness %.3f, under the dark-mode floor %.2f (%s)", nm, v, hex_lightness(v), floor, header))
      }
    }
  }
  p
}

# ---- the peak chart: peaks, not one interval; no typed values ----------------------------------
# Plan 0026 / ISSUES.md #33: our forecast is a mixture of cycle-count aliases, so the chart draws one mark per component.
# A renderer that reads the interval columns (lo68, hi68, lo95, hi95) of a forecast row draws it as one interval, which
# hides the shape (the median falls between peaks, where there is almost no probability).
# Returns data.frame(line, text) for each line of the named renderer's body that mentions an interval column.
find_interval_draw_js <- function(lines, renderer = "renderPredictionIntervals") {
  start <- grep(sprintf("^(async )?function %s\\(", renderer), lines)
  empty <- data.frame(line = integer(), text = character(), stringsAsFactors = FALSE)
  if (length(start) != 1L) {
    return(empty)
  }
  end <- grep("^}", lines)
  end <- end[end > start][1]
  if (is.na(end)) end <- length(lines)
  at <- seq(start, end)
  hit <- grepl("\\b(lo|hi)(68|95)\\b", lines[at])
  data.frame(line = at[hit], text = trimws(lines[at][hit]), stringsAsFactors = FALSE)
}

# Number literals in the code of a pure chart-data module. 0 and 1 (identity, bounds) pass; any other number is a
# typed value unless its line says why: "// unit:" (a unit conversion) or "// design:" (a drawing size, not data).
find_literal_numbers_js <- function(lines) {
  code <- gsub("(?s)/\\*.*?\\*/", " ", paste(lines, collapse = "\n"), perl = TRUE)
  code <- strsplit(code, "\n", fixed = TRUE)[[1]]
  marked <- grepl("//\\s*(unit|design):", code)
  code <- sub("//.*$", "", code)
  code <- gsub("\"(?:[^\"\\\\]|\\\\.)*\"|`[^`]*`", "\"\"", code, perl = TRUE)   # string and template literals are not code numbers
  found <- regmatches(code, gregexpr("(?<![A-Za-z0-9_.])[0-9]+(\\.[0-9]+)?(?![A-Za-z0-9_])", code, perl = TRUE))
  rows <- lapply(seq_along(code), function(i) {
    v <- setdiff(found[[i]], c("0", "1"))
    if (length(v) == 0L || marked[i]) NULL else data.frame(line = i, text = paste(v, collapse = ", "), stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, rows)
  if (is.null(out)) data.frame(line = integer(), text = character(), stringsAsFactors = FALSE) else out
}

# ---- the chart sources ------------------------------------------------------------------------
# A relative import or re-export at the start of a line: `import ... from "./x.js"`, `import "./x.js"`,
# `export {...} from "./x.js"`, `export * from "./x.js"`. Group 1 is the path. Bare names, URLs and dynamic
# import("./x.js") calls do not match.
JS_LOCAL_IMPORT <- "(?m)^[ \\t]*(?:import[ \\t]*(?:[^;(\"'][^;]*?from[ \\t]*)?|export[ \\t]*(?:\\*|\\{)[^;]*?from[ \\t]*)[\"'](\\.{1,2}/[^\"']+)[\"']"

# The entry module and every local module it imports, transitively: the entry first, then each module in the order it
# is first reached, each once (so a cycle ends). A missing file is an error naming it and the module that imports it.
js_module_closure <- function(entry) {
  if (!file.exists(entry)) {
    cli::cli_abort(c("x" = "The module {.path {entry}} does not exist."))
  }
  found <- normalizePath(entry)
  i <- 1L
  while (i <= length(found)) {
    text <- paste(readLines(found[i], warn = FALSE, encoding = "UTF-8"), collapse = "\n")
    hits <- regmatches(text, gregexpr(JS_LOCAL_IMPORT, text, perl = TRUE))[[1]]
    for (spec in sub(JS_LOCAL_IMPORT, "\\1", hits, perl = TRUE)) {
      path <- file.path(dirname(found[i]), spec)
      if (!file.exists(path)) {
        cli::cli_abort(c("x" = "{.path {found[i]}} imports {.val {spec}}, which does not exist."))
      }
      path <- normalizePath(path)
      if (!path %in% found) found <- c(found, path)
    }
    i <- i + 1L
  }
  found
}

# The chart sources of a dashboard directory: the entry module every page imports (lib/charts.js) and the modules split
# out of it (lib/charts-<part>.js) that it reaches. The shared modules it also imports (dash.js, astro.js, peaks.js,
# prefs.js) are not chart sources: every lib/*.js file has its own scans in check_dashboard().
CHART_ENTRY <- file.path("lib", "charts.js")
CHART_MODULE_PATTERN <- "^charts(-[a-z0-9-]+)?\\.js$"
chart_sources <- function(dir) {
  found <- js_module_closure(file.path(dir, CHART_ENTRY))
  found[grepl(CHART_MODULE_PATTERN, basename(found))]
}

# ---- everything, over a dashboard directory ----------------------------------------------------
# Allow-list of typed numbers: each entry says why it is not a data value.
DASHBOARD_NUMBER_ALLOW <- no_allow()

check_dashboard <- function(dir, site = file.path(dir, "_site"),
                            allow = DASHBOARD_NUMBER_ALLOW,
                            label_allow = {
                              allow_path <- file.path(dirname(normalizePath(dir)), LABEL_ALLOW_PATH)
                              if (file.exists(allow_path)) read_label_allow(allow_path) else NULL   # a scratch dashboard folder has none
                            }) {
  rows <- list()
  add <- function(check, file, detail) {
    rows[[length(rows) + 1L]] <<- data.frame(check = check, file = file, detail = detail,
                                             stringsAsFactors = FALSE)
  }
  read <- function(p) readLines(p, warn = FALSE)
  page_files <- vapply(DASHBOARD_PAGES, function(p) p$file, character(1))
  for (f in list.files(dir, pattern = "\\.qmd$")) {
    # a chart page is read with its shared shell filled in (qmd_expand), so the title and question it takes from
    # its front matter are checked too; line numbers are then those of the expanded page
    lines <- read(file.path(dir, f))
    if (f %in% page_files) lines <- qmd_expand(lines, dir)
    h <- find_typed_numbers_qmd(lines, allow)
    for (i in seq_len(nrow(h))) add("typed number in prose", f, sprintf("line %d: %s", h$line[i], h$text[i]))
  }
  for (f in list.files(file.path(dir, "lib"), pattern = "\\.js$")) {
    lines <- read(file.path(dir, "lib", f))
    h <- find_typed_numbers_js(lines, allow)
    for (i in seq_len(nrow(h))) add("typed number in a sentence", file.path("lib", f), sprintf("line %d: %s", h$line[i], h$text[i]))
    for (u in find_unpinned_cdn(lines)) add("unpinned CDN version", file.path("lib", f), u)
    for (cl in find_url_registered_tables(lines)) add("table read by URL", file.path("lib", f), gsub("\\s+", " ", cl))
    if (!is.null(label_allow)) {
      h <- find_unlinked_labels(lines, label_allow)
      for (i in seq_len(nrow(h))) add("label without a glossary link", file.path("lib", f), sprintf("line %d: %s", h$line[i], h$label[i]))
    }
  }
  if (file.exists(file.path(dir, CHART_ENTRY))) {
    for (f in chart_sources(dir)) {
      h <- find_interval_draw_js(read(f))
      for (i in seq_len(nrow(h))) add("a forecast drawn as one interval", file.path("lib", basename(f)), sprintf("line %d: %s", h$line[i], h$text[i]))
    }
  }
  peaks_js <- file.path(dir, "lib", "peaks.js")
  if (file.exists(peaks_js)) {
    h <- find_literal_numbers_js(read(peaks_js))
    for (i in seq_len(nrow(h))) add("typed value in the peak chart data", file.path("lib", "peaks.js"), sprintf("line %d: %s", h$line[i], h$text[i]))
  }
  # a glossary link (prose, script or chart caption) to a term that is not in glossary.json
  gj <- file.path(dir, "glossary.json")
  if (file.exists(gj)) {
    known <- names(jsonlite::read_json(gj)$terms)
    for (f in c(list.files(dir, pattern = "\\.qmd$"), file.path("lib", list.files(file.path(dir, "lib"), pattern = "\\.js$")))) {
      for (id in setdiff(unique(find_glossary_term_refs(read(file.path(dir, f)))), known)) {
        add("unknown glossary term", f, id)
      }
    }
  } else {
    add("glossary data", "glossary.json", "not found: build the glossary before the dashboard checks")
  }
  v <- js_versions(read(file.path(dir, "lib", "dash.js")))
  for (nm in names(v)[!grepl("^[0-9]+\\.[0-9]+\\.[0-9]+$", v)]) add("unpinned CDN version", "lib/dash.js", paste0("VERSIONS.", nm, " = ", v[[nm]]))
  for (p in css_token_problems(read(file.path(dir, "css", "dashboard.css")))) add("css tokens", "css/dashboard.css", p)
  for (p in css_dark_ink_problems(read(file.path(dir, "css", "dashboard.css")))) add("dark ink lightness", "css/dashboard.css", p)
  css_files <- file.path(dir, "css", c("dashboard.css", "artifact.css"))
  for (p in css_type_scale_problems(unlist(lapply(css_files[file.exists(css_files)], read)))) add("type scale", "css", p)
  if (file.exists(file.path(dir, "catalogue.csv")) && file.exists(gj)) {
    for (p in catalogue_term_problems(read_catalogue(file.path(dir, "catalogue.csv")), names(jsonlite::read_json(gj)$terms))) add("tab label without a glossary term", "catalogue.csv", p)
  }
  for (p in find_unlinked_pages(read(file.path(dir, "_nav.html")), DASHBOARD_PAGES)) add("page not in the nav", "_nav.html", p)
  if (is.null(site)) {
    # source-only run (no rendered site): the page checks are skipped on purpose
  } else if (dir.exists(site)) {
    for (p in sub("\\.qmd$", ".html", vapply(DASHBOARD_PAGES, function(x) x$file, character(1)))) {
      if (!file.exists(file.path(site, p))) add("page not rendered", p, "listed in DASHBOARD_PAGES but absent from the rendered site")
    }
    for (f in list.files(site, pattern = "\\.html$")) {
      html <- read(file.path(site, f))
      s <- find_stacked_cards(html)
      for (i in seq_len(nrow(s))) add("stacked cards", f, sprintf("%s card at character %d", s$kind[i], s$at[i]))
      for (h in find_external_hosts(html)) add("external host not allowed", f, h)
    }
  } else {
    add("rendered site", "_site", "not found: render the dashboard before the page checks")
  }
  if (length(rows) == 0) {
    return(data.frame(check = character(), file = character(), detail = character(), stringsAsFactors = FALSE))
  }
  do.call(rbind, rows)
}
