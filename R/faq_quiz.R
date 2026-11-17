# STUB (plans/0035-faq-quiz.md, step 1): every entry point exists and fails, so the tests can be seen red before the code is written.
QUIZ_YML_PATH <- "quiz/quiz.yml"
QUIZ_JSON_PATH <- "quiz/quiz.json"
QUIZ_PAGE_PATH <- "dashboard/_quiz.md"

quiz_stub <- function() cli::cli_abort("stub: not implemented")
quiz_read_inputs <- function(values_path, glossary_path, words_paths) quiz_stub()
quiz_build_bank <- function(values_path, glossary_path, words_paths, cfg) quiz_stub()
quiz_values_subdoc <- function(values, templates) quiz_stub()
quiz_pair_pool <- function(values, column, cfg) quiz_stub()
quiz_bank_json <- function(bank) quiz_stub()
quiz_numeric_literals <- function(path) quiz_stub()
