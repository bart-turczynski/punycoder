.onLoad <- function(libname, pkgname) {
  current_strict <- getOption("punycoder.strict")
  if (is.null(current_strict)) {
    options(punycoder.strict = TRUE)
  }
}

.onAttach <- function(libname, pkgname) {
  if (interactive()) {
    packageStartupMessage(
      "punycoder: Unicode and Punycode Domain Name Processing\n",
      "Type ?punycoder for help or see vignette('punycoder-intro')"
    )
  }
}

.onUnload <- function(libpath) {
  # Clean up any resources when package is unloaded
  library.dynam.unload("punycoder", libpath)
}
