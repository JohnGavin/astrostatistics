# The wiring of the GitHub Actions shard pilot against its plan (plans/0038-actions-shard-pilot.md): the settings table
# of the plan equals CONFIG_PILOT, and the workflow does what the plan says (dispatch only, the token in one step,
# pinned actions, the timeout of the config, no input read as code). Offline.
testthat::local_edition(3)

plan_path <- file.path(project_root, "plans", "0038-actions-shard-pilot.md")
wf_path <- file.path(project_root, ".github", "workflows", "shard-pilot.yml")
read_wf <- function(path = wf_path) yaml::read_yaml(path)

# the steps of a parsed workflow as one list: job, name, run, env, uses
wf_steps <- function(wf) {
  out <- list()
  for (job in names(wf$jobs)) {
    for (st in wf$jobs[[job]]$steps) {
      out[[length(out) + 1L]] <- list(job = job, name = st$name, run = st$run %||% "", env = st$env, uses = st$uses %||% "")
    }
  }
  out
}
# the places a workflow mentions a secret: (job, step) pairs, plus "(workflow)" / "(job)" for env blocks above a step.
# A secret is reached by `secrets.NAME`, `secrets['NAME']`, the whole context with toJSON(secrets) (or any function of
# `secrets`), or, for a job that calls another workflow, `secrets: inherit`.
SECRET_REF <- "\\bsecrets\\s*(\\.|\\[)|[(,]\\s*secrets\\s*[,)]"
wf_secret_places <- function(wf) {
  has <- function(x) any(grepl(SECRET_REF, unlist(x), perl = TRUE))
  inherits_all <- function(x) identical(x$secrets, "inherit")
  places <- character()
  if (has(wf$env)) places <- c(places, "(workflow)")
  for (job in names(wf$jobs)) {
    j <- wf$jobs[[job]]
    if (has(j$env)) places <- c(places, paste0(job, " / (job)"))
    if (inherits_all(j)) places <- c(places, paste0(job, " / (secrets: inherit)"))
    for (st in j$steps) {
      if (has(st[c("env", "with", "run", "if")])) places <- c(places, paste0(job, " / ", st$name))
    }
  }
  places
}

test_that("the settings table of plan 0038 equals CONFIG_PILOT, key by key", {
  lines <- readLines(plan_path, warn = FALSE)
  rows <- grep("^\\| `pilot_[a-z0-9_]+` \\|", lines, value = TRUE)
  keys <- sub("^\\| `([^`]+)`.*$", "\\1", rows)
  vals <- trimws(sub("^\\| `[^`]+` \\| ([^|]*)\\|.*$", "\\1", rows))
  expect_gte(length(keys), 10L)
  expect_identical(anyDuplicated(keys), 0L)
  for (i in seq_along(keys)) {
    expect_true(keys[i] %in% names(CONFIG_PILOT), info = keys[i])
    expect_equal(as.numeric(vals[i]), as.numeric(CONFIG_PILOT[[keys[i]]]), info = keys[i])
  }
})

test_that("every setting the verdict reads is in the plan's table (so a threshold cannot move without a plan)", {
  lines <- readLines(plan_path, warn = FALSE)
  in_plan <- sub("^\\| `([^`]+)`.*$", "\\1", grep("^\\| `pilot_[a-z0-9_]+` \\|", lines, value = TRUE))
  read_by_verdict <- unique(grep("^pilot_", all.names(body(pilot_verdict)), value = TRUE))
  read_by_verdict <- Filter(function(n) !exists(n, mode = "function"), read_by_verdict) # the helpers it calls are not settings
  expect_gt(length(read_by_verdict), 4L)
  # pilot_projection_jobs only labels the reported projection rows; it decides nothing, so the plan does not fix it
  expect_identical(setdiff(read_by_verdict, c(in_plan, "pilot_projection_jobs")), character(0))
})

test_that("the workflow starts by hand only, with the two inputs the plan names", {
  wf <- read_wf()
  expect_identical(ci_budget_trigger_block(wf)$names, "workflow_dispatch")
  inputs <- wf[["on"]]$workflow_dispatch$inputs %||% wf[[which(names(wf) %in% c("on", "TRUE"))[1]]]$workflow_dispatch$inputs
  expect_setequal(names(inputs), c("run_label", "shards"))
  expect_identical(wf$permissions, list(contents = "read"))
  expect_true(isTRUE(wf$concurrency[["cancel-in-progress"]]))
})

test_that("the shard job's timeout is the config's, and each job has the hosted-ok line (ci-budget rules hold for the file)", {
  wf <- read_wf()
  expect_equal(wf$jobs$shard[["timeout-minutes"]], CONFIG_PILOT$pilot_job_timeout_minutes)
  expect_gte(wf$jobs$preflight[["timeout-minutes"]], 68) # the cold Nix build of tests.yml's note
  v <- ci_budget_check(wf_path)
  expect_equal(nrow(v), 0L, info = ci_budget_report(v))
})

test_that("the matrix is the shard list of the preflight job, one job per shard, none cancelled by another's failure", {
  wf <- read_wf()
  expect_identical(wf$jobs$shard$needs, "preflight")
  expect_match(wf$jobs$shard$strategy$matrix$shard, "fromJSON(needs.preflight.outputs.shards)", fixed = TRUE)
  expect_false(wf$jobs$shard$strategy[["fail-fast"]])
  expect_match(wf$jobs$preflight$outputs$shards, "steps.plan.outputs.shards", fixed = TRUE)
})

test_that("the token is named in exactly one step, as HF_TOKEN, the one that uploads; never in the fetch step", {
  wf <- read_wf()
  places <- wf_secret_places(wf)
  expect_length(places, 1L)
  expect_match(places, "Upload the shard")
  up <- Filter(function(s) grepl("Upload the shard", s$name), wf_steps(wf))[[1]]
  expect_match(up$run, "--phase=upload", fixed = TRUE)
  expect_identical(names(up$env), "HF_TOKEN")
  expect_identical(up$env$HF_TOKEN, paste0("${{ secrets.", CONFIG_PILOT$pilot_secret_name, " }}"))
  comp <- Filter(function(s) grepl("--phase=compute", s$run, fixed = TRUE), wf_steps(wf))
  expect_length(comp, 1L)
  expect_null(comp[[1]]$env)
  expect_false(grepl("TOKEN", comp[[1]]$run, fixed = TRUE))
})

test_that("the secret check can fail: a token in the fetch step, a job env or the workflow env is found", {
  wf <- read_wf()
  bad <- wf
  i <- which(vapply(bad$jobs$shard$steps, function(s) grepl("--phase=compute", s$run %||% "", fixed = TRUE), logical(1)))
  bad$jobs$shard$steps[[i]]$env <- list(HF_TOKEN = "${{ secrets.X }}")
  expect_length(wf_secret_places(bad), 2L)
  bad2 <- wf
  bad2$jobs$shard$env$HF_TOKEN <- "${{ secrets.X }}"
  expect_true("shard / (job)" %in% wf_secret_places(bad2))
  bad3 <- wf
  bad3$env <- list(T = "${{ secrets.X }}")
  expect_true("(workflow)" %in% wf_secret_places(bad3))
})

test_that("the secret check also finds toJSON(secrets), an index into secrets and `secrets: inherit`", {
  wf <- read_wf()
  i <- which(vapply(wf$jobs$shard$steps, function(s) grepl("--phase=compute", s$run %||% "", fixed = TRUE), logical(1)))
  for (txt in c("${{ toJSON(secrets) }}", "${{ secrets['ASTRO_PILOT_HF_TOKEN'] }}", "${{ format('{0}', secrets) }}",
                "${{ secrets.ASTRO_PILOT_HF_TOKEN }}")) {
    bad <- wf
    bad$jobs$shard$steps[[i]]$env <- list(ALL = txt)
    expect_length(wf_secret_places(bad), 2L)
  }
  inh <- wf
  inh$jobs$shard$secrets <- "inherit"
  expect_true("shard / (secrets: inherit)" %in% wf_secret_places(inh))
  # words that merely contain "secrets" are not a reference
  ok <- wf
  ok$jobs$shard$steps[[i]]$env <- list(NOTE = "no_secrets_here and ${{ matrix.shard }}")
  expect_length(wf_secret_places(ok), 1L)
})

test_that("the read back is its own step: after the upload, no token, no secret, anonymous", {
  wf <- read_wf()
  steps <- wf_steps(wf)
  names_ <- vapply(steps, function(s) s$name, character(1))
  rb <- Filter(function(s) grepl("--phase=readback", s$run, fixed = TRUE), steps)
  expect_length(rb, 1L)
  expect_null(rb[[1]]$env)
  expect_false(grepl("TOKEN|secrets", rb[[1]]$run))
  expect_gt(which(names_ == rb[[1]]$name), which(grepl("Upload the shard", names_)))
  # and the upload step no longer reads back
  up <- Filter(function(s) grepl("Upload the shard", s$name), steps)[[1]]
  expect_false(grepl("readback", up$run, fixed = TRUE))
})

test_that("no checkout keeps the repository token: persist-credentials is false on every checkout", {
  wf <- read_wf()
  co <- list()
  for (job in names(wf$jobs)) {
    for (st in wf$jobs[[job]]$steps) if (grepl("^actions/checkout@", st$uses %||% "")) co[[length(co) + 1L]] <- st
  }
  expect_length(co, 2L)
  for (st in co) expect_identical(st$with[["persist-credentials"]], FALSE)
})

test_that("no workflow input is put into a command as text: inputs travel by env, and run lines never mention inputs.", {
  wf <- read_wf()
  runs <- vapply(wf_steps(wf), function(s) s$run, character(1))
  expect_false(any(grepl("\\$\\{\\{", runs)))
  pre <- Filter(function(s) identical(s$job, "preflight") && grepl("pilot_preflight", s$run, fixed = TRUE), wf_steps(wf))[[1]]
  expect_setequal(names(pre$env), c("INPUT_LABEL", "INPUT_SHARDS"))
  expect_match(pre$run, "--label=\"$INPUT_LABEL\"", fixed = TRUE)
})

test_that("every action is pinned to a full commit SHA that tests.yml also uses", {
  uses <- unique(Filter(nzchar, vapply(wf_steps(read_wf()), function(s) s$uses, character(1))))
  expect_gt(length(uses), 2L)
  expect_true(all(grepl("@[0-9a-f]{40}$", uses)))
  tests_uses <- unique(unlist(lapply(yaml::read_yaml(file.path(project_root, ".github", "workflows", "tests.yml"))$jobs$tests$steps,
                                     function(s) s$uses)))
  expect_identical(setdiff(uses, tests_uses), character(0))
})

test_that("the workflow runs only scripts that exist, and the hf shell is the one nix file the plan names", {
  runs <- paste(vapply(wf_steps(read_wf()), function(s) s$run, character(1)), collapse = "\n")
  scripts <- unique(regmatches(runs, gregexpr("scripts/[A-Za-z0-9_]+\\.R", runs))[[1]])
  expect_gt(length(scripts), 1L)
  for (s in scripts) expect_true(file.exists(file.path(project_root, s)), info = s)
  expect_match(runs, CONFIG_PILOT$pilot_hf_nix, fixed = TRUE)
  nix <- readLines(file.path(project_root, CONFIG_PILOT$pilot_hf_nix), warn = FALSE)
  expect_true(any(grepl("huggingface-hub", nix, fixed = TRUE)))
  expect_true(any(grepl("default.nix", nix, fixed = TRUE))) # the pin is read from default.nix, one home
  expect_false(any(grepl("fetchTarball \"https", nix))) # no second typed copy of the address
})

test_that("the upload script a job runs inside the hf shell exists and keeps its append and prefix safeguards", {
  sh <- readLines(file.path(project_root, "scripts", "upload_hf.sh"), warn = FALSE)
  expect_true(any(grepl("ASTRO_HF_APPEND", sh, fixed = TRUE)))
  expect_true(any(grepl("already exists in", sh, fixed = TRUE))) # append mode refuses an existing path
})
