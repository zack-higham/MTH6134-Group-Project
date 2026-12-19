# run_all.R — runs every script in code/ in numerical order, from a clean state.
# Use before each lecturer check (weeks 5, 8, 11):
#   1. Restart R (Session > Restart R) with the .Rproj open.
#   2. source("run_all.R")
# Each script runs in its own environment, so one script can't silently rely on
# objects left over from another. Report all failures before returning a failing exit status.

# Only the numbered scripts (00_..., 01a_..., 04e_...). Other files in code/,
# such as rough drafts, are kept but not run.
dir.create("outputs", showWarnings = FALSE)
scripts <- sort(list.files("code", pattern = "^[0-9].*\\.R$", full.names = TRUE))

results <- data.frame(script = basename(scripts), status = "", message = "",
                      stringsAsFactors = FALSE)

for (i in seq_along(scripts)) {
  cat("\n==== Running", scripts[i], "====\n")
  # Clear the global environment before each script (05/11/2026). Each script
  # loads the data with source("code/00_load_data.R"), which writes to the
  # global environment, so without this a script that forgot the loader would
  # still run using the previous script's data.
  rm(list = setdiff(ls(globalenv(), all.names = TRUE),
                    c("scripts", "results", "i")),
     envir = globalenv())
  res <- tryCatch({
    source(scripts[i], local = new.env(), echo = FALSE)
    c("OK", "")
  }, error = function(e) c("FAILED", conditionMessage(e)))
  # close any plotting device a failed script left open
  while (!is.null(dev.list())) dev.off()
  results$status[i]  <- res[1]
  results$message[i] <- res[2]
}

cat("\n==== Summary ====\n")
print(results, right = FALSE)
if (any(results$status == "FAILED")) {
  stop("Failed scripts: ", paste(results$script[results$status == "FAILED"],
                                  collapse = ", "), call. = FALSE)
}
