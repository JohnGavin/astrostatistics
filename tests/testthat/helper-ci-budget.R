# The checker behind tests/testthat/test-ci-budget.R (astrostatistics#39, llm#1873).
#
# A private repo's GitHub-hosted Actions minutes come out of a 2,000-minute monthly allowance shared with the owner's
# other private repos (November 2026 used 1,512 of them here). This repo is now public, so hosted minutes are free,
# but the bound stays structural: a hosted job needs the named reason `# hosted-ok: public repo` above its
# `runs-on:` (so a hosted runner is a decision, not a default), and a workflow cannot start on every branch push or on
# a schedule. A self-hosted runner must never be attached to a public repo: fork pull requests could run code on it.
#
# ci_budget_check(path) returns one row per broken rule: file, job ("(workflow)" for a trigger rule), rule, message.
# No rows means the workflow follows every rule. The rules:
#   runs-on          a job's runs-on includes `self-hosted`, unless the line directly above that job's `runs-on:` is
#                    exactly `# hosted-ok: public repo` (per job; any other reason does not count)
#   timeout-minutes  every job sets timeout-minutes
#   triggers         only pull_request (branches exactly main), push (branches exactly main), workflow_dispatch, and
#                    schedule only when the line directly above `schedule:` is `# schedule-ok: <reason>` with a real
#                    reason of at least CI_BUDGET_SCHEDULE_MIN_WORDS words (the literal placeholder `<reason>` does not
#                    count; a marker elsewhere in the file does not count), like `hosted-ok` above `runs-on`
#                    (owner decision: a scheduled run is a decision with a stated reason, not a default)
#   concurrency      the workflow or the job sets concurrency with cancel-in-progress: true

CI_BUDGET_HOSTED_OK <- "# hosted-ok: public repo"
CI_BUDGET_TRIGGERS <- c("pull_request", "push", "workflow_dispatch")
CI_BUDGET_SCHEDULE_OK <- "# schedule-ok: <reason>"
CI_BUDGET_SCHEDULE_MIN_WORDS <- 3L

# TRUE when the line directly above the (first) `schedule:` line of the raw text is `# schedule-ok:` followed by a reason of at
# least CI_BUDGET_SCHEDULE_MIN_WORDS words that is not the placeholder `<reason>`. No `schedule:` line: FALSE.
ci_budget_schedule_ok <- function(lines) {
  at <- grep("^\\s+schedule:\\s*(#.*)?$", lines)
  if (length(at) == 0L || at[1L] < 2L) {
    return(FALSE)
  }
  above <- lines[at[1L] - 1L]
  if (!grepl("^\\s*#\\s*schedule-ok:", above)) {
    return(FALSE)
  }
  reason <- trimws(sub("^\\s*#\\s*schedule-ok:", "", above))
  words <- strsplit(reason, "\\s+")[[1L]]
  words <- words[nzchar(words)]
  length(words) >= CI_BUDGET_SCHEDULE_MIN_WORDS && !grepl("<reason>", reason, fixed = TRUE)
}

ci_budget_row <- function(file, job, rule, message) {
  data.frame(file = file, job = job, rule = rule, message = message, stringsAsFactors = FALSE)
}

# The runs-on lines of the raw text, by job: the line before each job's first `runs-on:` (trimmed), or NA.
ci_budget_line_above_runs_on <- function(lines, job_names) {
  start <- grep("^jobs:\\s*(#.*)?$", lines)
  out <- stats::setNames(rep(NA_character_, length(job_names)), job_names)
  if (length(start) != 1L) {
    return(out)
  }
  body <- seq.int(start + 1L, length(lines))
  header <- body[grepl("^  [^ #][^:]*:\\s*(#.*)?$", lines[body])]
  for (j in seq_along(header)) {
    name <- trimws(sub(":.*$", "", lines[header[j]]))
    name <- gsub("^[\"']|[\"']$", "", name)
    last <- if (j < length(header)) header[j + 1L] - 1L else length(lines)
    block <- seq.int(header[j] + 1L, max(last, header[j] + 1L))
    block <- block[block <= length(lines)]
    hit <- block[grepl("^\\s+runs-on:", lines[block])]
    if (name %in% job_names && length(hit) >= 1L && hit[1L] > 1L) {
      out[[name]] <- trimws(lines[hit[1L] - 1L])
    }
  }
  out
}

# The trigger names: the block is under `on` (a string key) or `TRUE` (YAML 1.1 reads a bare `on` as a boolean).
ci_budget_trigger_block <- function(wf) {
  key <- intersect(c("on", "TRUE"), names(wf))
  if (length(key) == 0L) {
    return(list(found = FALSE, block = NULL, names = character()))
  }
  block <- wf[[key[1L]]]
  # `on: push` and `on: [push, pull_request]` are the short forms: the names are the values.
  trig <- if (is.list(block)) names(block) else as.character(unlist(block))
  list(found = TRUE, block = block, names = if (is.null(trig)) character() else trig)
}

ci_budget_check <- function(path) {
  file <- basename(path)
  lines <- readLines(path, warn = FALSE)
  wf <- yaml::read_yaml(path)
  rows <- list()
  add <- function(job, rule, message) rows[[length(rows) + 1L]] <<- ci_budget_row(file, job, rule, message)

  # triggers
  trig <- ci_budget_trigger_block(wf)
  if (!trig$found) {
    add("(workflow)", "triggers", "no trigger block (`on`) found")
  } else {
    allowed <- if (ci_budget_schedule_ok(lines)) c(CI_BUDGET_TRIGGERS, "schedule") else CI_BUDGET_TRIGGERS
    extra <- setdiff(trig$names, allowed)
    if (length(extra) > 0L) {
      add("(workflow)", "triggers", paste0("trigger not allowed: ", paste(extra, collapse = ", "),
                                           " (allowed: ", paste(allowed, collapse = ", "),
                                           if ("schedule" %in% extra) paste0("; schedule needs a comment line `", CI_BUDGET_SCHEDULE_OK,
                                                                              "` directly above `schedule:`, with a reason of at least ", CI_BUDGET_SCHEDULE_MIN_WORDS,
                                                                              " words") else "", ")"))
    }
    for (ev in intersect(trig$names, c("pull_request", "push"))) {
      branches <- if (is.list(trig$block)) as.character(unlist(trig$block[[ev]]$branches)) else character()
      if (!identical(branches, "main")) {
        add("(workflow)", "triggers", paste0(ev, " must have `branches: [main]` exactly (found: ",
                                             if (length(branches)) paste(branches, collapse = ", ") else "none", ")"))
      }
    }
  }

  # per job
  jobs <- wf$jobs
  if (length(jobs) == 0L) {
    add("(workflow)", "runs-on", "no jobs found")
    return(do.call(rbind, rows))
  }
  above <- ci_budget_line_above_runs_on(lines, names(jobs))
  cancels <- function(conc) is.list(conc) && isTRUE(conc[["cancel-in-progress"]])
  top_cancel <- cancels(wf$concurrency)
  for (job in names(jobs)) {
    spec <- jobs[[job]]
    runs_on <- as.character(unlist(spec[["runs-on"]]))
    if (!("self-hosted" %in% runs_on) && !identical(above[[job]], CI_BUDGET_HOSTED_OK)) {
      add(job, "runs-on", paste0("runs-on is [", paste(runs_on, collapse = ", "), "], not self-hosted; a hosted job needs the line `",
                                 CI_BUDGET_HOSTED_OK, "` directly above its runs-on (line above is: ",
                                 if (is.na(above[[job]])) "none" else above[[job]], ")"))
    }
    if (is.null(spec[["timeout-minutes"]])) {
      add(job, "timeout-minutes", "job has no timeout-minutes")
    }
    if (!top_cancel && !cancels(spec$concurrency)) {
      add(job, "concurrency", "neither the workflow nor the job sets concurrency with cancel-in-progress: true")
    }
  }
  if (length(rows) == 0L) {
    return(ci_budget_row(character(), character(), character(), character()))
  }
  do.call(rbind, rows)
}

# One printable text for expect_equal(nrow(), 0, info =): every broken rule, naming file, job and rule.
ci_budget_report <- function(violations) {
  paste0(violations$file, " / job ", violations$job, " / rule ", violations$rule, ": ", violations$message, collapse = "\n")
}
