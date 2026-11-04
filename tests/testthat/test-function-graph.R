test_that("the pipeline's functions call each other without a cycle", {
  env <- new.env()
  sys.source(file.path(project_root, "config.R"), env)
  for (f in sort(list.files(file.path(project_root, "R"), pattern = "\\.R$", full.names = TRUE))) {
    sys.source(f, env)
  }
  expect_identical(function_call_cycles(env), list())
})

test_that("a pair of functions that call each other is reported as a cycle", {
  env <- new.env()
  assign("a_fn", function(x) if (x > 0) b_fn(x - 1) else 0, envir = env)
  assign("b_fn", function(x) a_fn(x), envir = env)
  assign("c_fn", function(x) a_fn(x), envir = env)
  expect_identical(unname(function_call_cycles(env)), list(c("a_fn", "b_fn")))
})
