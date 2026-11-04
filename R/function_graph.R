# Cycles among the pipeline's functions. targets puts every function a target
# uses into its dependency graph, with an edge for each function it calls, and
# tar_make() refuses to start when that graph has a cycle ("igraph::is_dag(graph)
# is not TRUE"). Two functions that call each other are such a cycle even when the
# recursion stops at run time. Returns a list with one character vector of
# function names per cycle; an empty list means none.
function_call_cycles <- function(env) {
  fns <- Filter(function(n) is.function(get(n, envir = env)), ls(env))
  if (length(fns) == 0L) {
    return(list())
  }
  edges <- do.call(rbind, lapply(fns, function(n) {
    calls <- intersect(codetools::findGlobals(get(n, envir = env)), setdiff(fns, n))
    if (length(calls) > 0L) data.frame(from = n, to = calls) else NULL
  }))
  if (is.null(edges)) {
    return(list())
  }
  g <- igraph::graph_from_data_frame(edges, vertices = fns)
  comp <- igraph::components(g, mode = "strong")
  lapply(which(comp$csize > 1L), function(b) sort(names(comp$membership)[comp$membership == b]))
}
