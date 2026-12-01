library(testthat)

# /data with fips: the optional `scale` (EJAM#764). Runs the real route and
# fipper() bodies with EJAM's FIPS helpers and ejamit() replaced by stubs, so no
# EJAM data is loaded.
controller_file <- if (file.exists("rest_controller.r")) "rest_controller.r" else "../rest_controller.r"
controller <- parse(controller_file)
api <- new.env(parent = globalenv())
api$`%||%` <- function(x, y) if (is.null(x)) y else x
for (expr in controller) {
  if (is.call(expr) && identical(expr[[1]], as.name("<-")) &&
      is.call(expr[[3]]) && identical(expr[[3]][[1]], as.name("function"))) {
    eval(expr, api)
  }
}
routes <- lapply(Filter(function(expr) is.call(expr) && identical(expr[[1]], as.name("function")),
                        as.list(controller)), eval, envir = api)
post_data <- Filter(function(f) "geometries" %in% names(formals(f)), routes)[[1]]
new_response <- function() {
  res <- new.env()
  res$status <- 200L
  res
}

# Stubs: "10" is a state with counties 10001/10003/10005; "10001" is a county
# with two block groups.
api$name2fips <- function(x) {warning("not a name"); x}
api$fipstype <- function(x) unname(c(`2` = "state", `5` = "county", `7` = "city", `11` = "tract", `12` = "blockgroup")[as.character(nchar(x))])
api$fips_counties_from_statefips <- function(x) if (identical(x, "10")) c("10001", "10003", "10005") else NA
api$fips_bgs_in_fips <- function(x) {
  unique(c(x[nchar(x) == 12], if (any(x %in% c("10", "10001"))) c("100010401001", "100010401002")))
}
api$ejamit <- function(fips = NULL, radius, ...) {
  api$analyzed <- fips
  list(results_bysite = data.frame(ejam_uniq_id = fips))
}

test_that("block group fips without scale is analyzed as given", {
  res <- new_response()
  bgs <- c("100010401001", "100010401002")
  out <- post_data(fips = bgs, res = res)
  expect_identical(res$status, 200L)
  expect_identical(api$analyzed, bgs)
  for (blank in list(NULL, "", " ", NA)) {
    expect_identical(api$fipper(bgs, blank), bgs)
  }
})

test_that("other fips without scale is a clear 400 (was: 'argument is of length zero')", {
  for (fips in list("10001", "10", c("100010401001", "10001"))) {
    res <- new_response()
    out <- post_data(fips = fips, res = res)
    expect_identical(res$status, 400)
    expect_match(unlist(out$error), "scale must be specified")
  }
  for (blank in list(NULL, "", NA)) {
    expect_error(api$fipper("10001", blank), "scale must be specified")
  }
})

test_that("scale county and blockgroup still expand the area", {
  post_data(fips = "10", scale = "county", res = new_response())
  expect_identical(api$analyzed, c("10001", "10003", "10005"))
  post_data(fips = "10001", scale = " County ", res = new_response())
  expect_identical(api$analyzed, "10001")
  post_data(fips = "10001", scale = "blockgroup", res = new_response())
  expect_identical(api$analyzed, c("100010401001", "100010401002"))
})

test_that("an explicit scale is honored for a mixed list, in any order", {
  bg <- "100010401002"
  post_data(fips = c(bg, "10001"), scale = "blockgroup", res = new_response())
  first <- api$analyzed
  post_data(fips = c("10001", bg), scale = "blockgroup", res = new_response())
  expect_setequal(first, api$analyzed)
  expect_setequal(first, c("100010401001", "100010401002"))

  post_data(fips = c("10003", "10"), scale = "county", res = new_response())
  first <- api$analyzed
  post_data(fips = c("10", "10003"), scale = "county", res = new_response())
  expect_setequal(first, api$analyzed)
  expect_setequal(first, c("10001", "10003", "10005"))
  expect_false(anyDuplicated(first) > 0)
})

test_that("scale county rejects FIPS smaller than a county, and an area with no result is a 400", {
  for (fips in list("10001040100", c("10", "100010401001"))) {
    res <- new_response()
    out <- post_data(fips = fips, scale = "county", res = res)
    expect_identical(res$status, 400)
    expect_match(unlist(out$error), 'scale "county" needs state or county FIPS codes')
  }
  res <- new_response()
  out <- post_data(fips = "99", scale = "county", res = res)
  expect_identical(res$status, 400)
  expect_match(unlist(out$error), "No county was found")
})

test_that("scale state, city and tract return each FIPS as given when every FIPS is that type", {
  post_data(fips = c("10", "44"), scale = "state", res = new_response())
  expect_identical(api$analyzed, c("10", "44"))
  post_data(fips = "10001040100", scale = "Tract", res = new_response())
  expect_identical(api$analyzed, "10001040100")
  post_data(fips = "4835000", scale = "city", res = new_response())
  expect_identical(api$analyzed, "4835000")
  for (bad in list(list("10001", "tract"), list("10001", "state"), list(c("10", "10001"), "state"))) {
    res <- new_response()
    out <- post_data(fips = bad[[1]], scale = bad[[2]], res = res)
    expect_identical(res$status, 400)
    expect_match(unlist(out$error), "every FIPS code must be a")
  }
})

test_that("an unknown scale is a clear 400", {
  res <- new_response()
  out <- post_data(fips = "10001", scale = "zipcode", res = res)
  expect_identical(res$status, 400)
  expect_match(unlist(out$error), 'scale must be "blockgroup", "county", "tract", "city", or "state"')
})
