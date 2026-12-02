# Based on https://github.com/petegordon/RCloudRun
library(plumber)

r <- plumb("rest_controller.r")

# Report the installed EJAM package version in the Swagger/OpenAPI metadata,
# and preserve the build-time git ref separately as provenance.
r <- plumber::pr_set_api_spec(r, function(spec) {
  spec$info$version <- as.character(utils::packageVersion("EJAM"))

  ejam_ref <- Sys.getenv("EJAM_VERSION")
  if (nzchar(ejam_ref)) {
    description <- spec$info$description
    if (is.null(description) || length(description) != 1L || is.na(description)) {
      description <- ""
    }
    separator <- if (nzchar(description)) "\n\n" else ""
    spec$info$description <- paste0(
      description,
      separator,
      "Built from EJAM ref: ",
      ejam_ref
    )
  }

  # Archived EJAM v3 only: point to the article on known problems in its
  # results. Same condition and address as known_problems_footer() in
  # rest_controller.r, so this sentence never appears on a v4 deployment.
  if (isTRUE(tryCatch(utils::packageVersion("EJAM") < "4", error = function(e) FALSE))) {
    description <- spec$info$description
    if (is.null(description) || length(description) != 1L || is.na(description)) {
      description <- ""
    }
    separator <- if (nzchar(description)) "\n\n" else ""
    spec$info$description <- paste0(
      description,
      separator,
      "Some results from this archived version (v", as.character(utils::packageVersion("EJAM")),
      ") are known to be wrong for certain polygons, cities, ZIP codes and buffered areas. ",
      "See <https://docs-archive.ejanalysis.com/articles/known-problems.html>."
    )
  }

  spec
})

# Build two throwaway reports before accepting requests, so the first real
# report is as fast as later ones (EJAM#771). Never stops the API from starting.
tryCatch({
  source("warmup.R")
  warmup_reports()
}, error = function(e) message("EJAM warm-up: skipped after error: ", conditionMessage(e)))

r$run(port=8080, host="0.0.0.0")
