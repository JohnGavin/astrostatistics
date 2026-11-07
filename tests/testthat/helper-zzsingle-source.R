# The scan behind tests/testthat/test-flipped-single-source.R: the literals of an R source file that equal a value
# of the #24 settings (CONFIG_FLIPPED_TAIL in config.R). Every value has ONE home, config.R; a second copy typed
# in R/ or scripts/ is a defect even while correct.

# The #24 settings as leaves: one row per number or string, with the path of the leaf and its value.
ss_leaves <- function(config) {
  settings <- config[startsWith(names(config), "ft_")]
  rows <- list()
  walk <- function(x, path) {
    if (is.list(x)) {
      for (n in names(x)) walk(x[[n]], c(path, n))
    } else {
      for (k in seq_along(x)) {
        nm <- if (length(x) > 1L) (if (!is.null(names(x))) names(x)[k] else as.character(k)) else character()
        rows[[length(rows) + 1L]] <<- tibble::tibble(path = paste(c(path, nm), collapse = "."), text = as.character(x[[k]]),
                                                     is_number = is.numeric(x))
      }
    }
  }
  walk(settings, character())
  dplyr::bind_rows(rows)
}

# The literals of one file: number and string constants of the parse data, with their line.
ss_literals <- function(path = NULL, text = NULL) {
  exprs <- if (!is.null(text)) parse(text = text, keep.source = TRUE) else parse(path, keep.source = TRUE)
  pd <- utils::getParseData(exprs)
  pd <- pd[pd$terminal & pd$token %in% c("NUM_CONST", "STR_CONST"), ]
  num <- pd$token == "NUM_CONST"
  value <- ifelse(num, suppressWarnings(as.numeric(sub("L$", "", pd$text))), NA_real_)
  str <- ifelse(num, NA_character_, vapply(pd$text, function(x) {
    r <- tryCatch(eval(parse(text = x)), error = function(e) NA_character_)
    as.character(r)
  }, character(1), USE.NAMES = FALSE))
  keep <- (num & is.finite(value)) | (!num & !is.na(str))
  tibble::tibble(line = pd$line1[keep], kind = ifelse(num[keep], "number", "string"), number = value[keep], string = str[keep])
}

# The literals of `lits` (from ss_literals) that equal a leaf of `leaves`: file-independent hits with the leaf path.
ss_hits <- function(lits, leaves) {
  out <- list()
  for (i in seq_len(nrow(lits))) {
    m <- if (lits$kind[i] == "number") {
      leaves$path[leaves$is_number & suppressWarnings(as.numeric(leaves$text)) %in% lits$number[i]]
    } else {
      leaves$path[!leaves$is_number & leaves$text == lits$string[i]]
    }
    if (length(m) > 0L) {
      out[[length(out) + 1L]] <- tibble::tibble(line = lits$line[i], kind = lits$kind[i],
                                                value = if (lits$kind[i] == "number") format(lits$number[i], digits = 15) else lits$string[i],
                                                leaves = paste(m, collapse = ", "))
    }
  }
  if (length(out) == 0L) tibble::tibble(line = integer(), kind = character(), value = character(), leaves = character()) else dplyr::bind_rows(out)
}

# The calls of a parsed file to functions defined in R/ whose arguments do not match the definition: an argument the
# function does not have, or a required argument (no default) that is missing. `fenv`: an environment holding the
# functions of R/. A call that passes `...` is not judged. Returns one row per problem.
ss_call_problems <- function(file = NULL, text = NULL, fenv) {
  exprs <- if (!is.null(text)) parse(text = text, keep.source = FALSE) else parse(file, keep.source = FALSE)
  out <- list()
  note <- function(fname, what) out[[length(out) + 1L]] <<- tibble::tibble(fn = fname, problem = what)
  check <- function(e, fname) {
    fn <- get(fname, envir = fenv)
    if (any(vapply(as.list(e)[-1L], function(a) identical(a, quote(...)), logical(1)))) return(invisible())
    mc <- tryCatch(match.call(fn, e, expand.dots = TRUE), error = function(err) conditionMessage(err))
    if (is.character(mc)) return(note(fname, mc))
    f <- formals(fn)
    req <- setdiff(names(f)[vapply(f, function(x) is.symbol(x) && !nzchar(as.character(x)), logical(1))], "...")
    miss <- setdiff(req, names(as.list(mc)[-1L]))
    if (length(miss) > 0L) note(fname, paste("missing required:", paste(miss, collapse = ", ")))
  }
  walk <- function(e) {
    if (is.call(e)) {
      f <- e[[1L]]
      if (is.symbol(f)) {
        fname <- as.character(f)
        if (exists(fname, envir = fenv, inherits = FALSE) && is.function(get(fname, envir = fenv))) check(e, fname)
      }
      for (a in as.list(e)) if (!missing(a)) walk(a)
    } else if (is.expression(e) || is.pairlist(e)) {
      for (a in as.list(e)) if (!missing(a)) walk(a)
    }
    invisible()
  }
  for (e in as.list(exprs)) walk(e)
  if (length(out) == 0L) tibble::tibble(fn = character(), problem = character()) else dplyr::bind_rows(out)
}
