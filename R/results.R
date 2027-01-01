# Maximum number of per-domain blocks print.punycoder_validation emits.
.validation_print_max <- 10L

# Format a count for console display with thousands separators. A count has no
# decimal mark, but formatC() warns when it equals `big.mark`, as it does under
# options(OutDec = ",") (#43).
# @keywords internal
# @noRd
.fmt_count <- function(n) {
  formatC(n, big.mark = ",", decimal.mark = ".", format = "d")
}

# A name for console display: control characters escaped, as print() does it, so
# that a name can't add lines to the output, and cut where it is longer than any
# host name (#43).
#
# encodeString() takes time that grows with the square of a long name outside
# ASCII, so it gets only the start (#61). No character has more than 4 bytes, so
# 1,016 bytes hold the 254 characters that decide the cut. substr() would stop
# on a name that is not valid UTF-8. The byte 0xff after them never shows: R
# drops the encoding mark, which decides the escapes, from text that is ASCII.
# @keywords internal
# @noRd
.fmt_domain <- function(x) {
  if (!is.na(x) && nchar(x, "bytes") > 1016L) {
    start <- rawToChar(c(charToRaw(x)[seq_len(1016L)], as.raw(0xff)))
    Encoding(start) <- Encoding(x)
    x <- start
  }
  escaped <- encodeString(x)
  # In a string marked UTF-8, it leaves ASCII in overlong form as it is, and
  # nchar() stops on that. Without the mark, it reads the bytes in the locale's
  # encoding, and in UTF-8 it escapes them.
  if (is.na(nchar(escaped, allowNA = TRUE))) {
    Encoding(x) <- "unknown"
    escaped <- encodeString(x)
  }
  if (nchar(escaped) > 253L) {
    paste(substr(escaped, 1L, 253L), "... [cut]")
  } else {
    escaped
  }
}

# Strict flag recorded on a validation object; NA when the attribute is absent.
# @keywords internal
# @noRd
.validation_strict <- function(x) {
  strict <- attr(x, "strict", exact = TRUE)
  if (is.null(strict)) NA else strict
}

# "1 domain" / "N domains" for the count headers.
# @keywords internal
# @noRd
.fmt_domain_count <- function(n) {
  noun <- if (identical(as.integer(n), 1L)) "domain" else "domains"
  paste(.fmt_count(n), noun)
}

#' Print method for punycoder validation results
#'
#' Prints a count header followed by one block per domain, truncated to the
#' first 10 elements. A name is shown as \code{\link{print}} shows a string,
#' with control characters escaped, and is cut after 253 characters. Error
#' bullets carry the machine-readable error code in brackets; use
#' \code{\link[=summary.punycoder_validation]{summary()}} for counts by error
#' code across the whole vector.
#'
#' @param x A punycoder_validation object
#' @param ... Additional arguments (ignored)
#' @return Invisibly returns \code{x}.
#' @seealso \code{\link{summary.punycoder_validation}} for the aggregate view.
#' @examples
#' result <- validate_domain(c("example.com", "xn--bad-label-"))
#' print(result)
#' @export
print.punycoder_validation <- function(x, ...) {
  n <- length(x$domains)
  n_valid <- sum(x$valid)

  cat("Punycoder Domain Validation Results\n")
  cat("==================================\n\n")
  cat(sprintf(
    "%s: %s valid, %s invalid (strict = %s)\n\n",
    .fmt_domain_count(n), .fmt_count(n_valid), .fmt_count(n - n_valid),
    .validation_strict(x)
  ))

  for (i in seq_len(min(n, .validation_print_max))) {
    cat("Domain:", .fmt_domain(x$domains[i]), "\n")
    cat("Valid: ", x$valid[i], "\n")

    if (!x$valid[i] && length(x$errors[[i]]) > 0) {
      cat("Errors:\n")
      messages <- x$errors[[i]]
      codes <- if (is.null(x$error_codes)) character() else x$error_codes[[i]]
      for (j in seq_along(messages)) {
        code <- if (j <= length(codes)) codes[[j]] else NA_character_
        if (is.na(code)) {
          cat("  -", messages[[j]], "\n")
        } else {
          cat("  - ", messages[[j]], " [", code, "]\n", sep = "")
        }
      }
    }
    cat("\n")
  }

  if (n > .validation_print_max) {
    cat(sprintf(
      "... and %s more. Use summary() for counts by error code.\n",
      .fmt_count(n - .validation_print_max)
    ))
  }

  invisible(x)
}

#' Summarize punycoder validation results
#'
#' Condenses a \code{punycoder_validation} object into counts of failures by
#' machine-readable error code. The per-domain detail stays available on the
#' validation object itself (\code{$errors} / \code{$error_codes}) and in
#' \code{\link{print.punycoder_validation}}.
#'
#' @param object A punycoder_validation object
#' @param ... Additional arguments (ignored)
#' @return A data frame of class \code{"punycoder_validation_summary"} with one
#'   row per distinct error code, sorted by count descending, and columns:
#'   \describe{
#'     \item{error_code}{Character; the stable machine-readable error code.}
#'     \item{n}{Integer; how many domains reported that code.}
#'   }
#'   Input with no errors yields a zero-row data frame with the same columns.
#'   The result carries the attributes \code{n} (number of domains),
#'   \code{n_valid}, \code{n_invalid}, and \code{strict}. A part of it, or
#'   several bound together, prints as a plain data frame.
#' @seealso \code{\link{validate_domain}},
#'   \code{\link{print.punycoder_validation}}.
#' @examples
#' result <- validate_domain(c("example.com", "-bad.com", "bad_label.com"))
#' summary(result)
#' @export
summary.punycoder_validation <- function(object, ...) {
  codes <- unlist(object$error_codes, use.names = FALSE)
  if (is.null(codes)) {
    codes <- character()
  }
  counts <- table(codes)

  result <- data.frame(
    error_code = as.character(names(counts)),
    n = as.integer(counts),
    stringsAsFactors = FALSE
  )
  result <- result[order(-result$n, result$error_code), , drop = FALSE]
  row.names(result) <- NULL

  n <- length(object$domains)
  n_valid <- sum(object$valid)
  structure(
    result,
    class = c("punycoder_validation_summary", "data.frame"),
    n = n,
    n_valid = n_valid,
    n_invalid = n - n_valid,
    strict = .validation_strict(object)
  )
}

# Binds summaries as plain data frames. base's method keeps the attributes of
# one argument, and drops an argument without rows, so a summary without errors
# left the counts of another one (#62). A single summary stays as it is.
# @noRd
#' @export
rbind.punycoder_validation_summary <- function(..., deparse.level = 1) {
  if (...length() == 1L) {
    return(..1)
  }
  args <- lapply(list(...), function(x) {
    if (inherits(x, "punycoder_validation_summary")) {
      attributes(x)[c("n", "n_valid", "n_invalid", "strict")] <- NULL
      class(x) <- setdiff(class(x), "punycoder_validation_summary")
    }
    x
  })
  # No summary is left, so this can't come back here.
  do.call(rbind, c(args, deparse.level = deparse.level))
}

#' Print method for punycoder validation summaries
#'
#' @param x A punycoder_validation_summary object, as returned by
#'   \code{\link{summary.punycoder_validation}}
#' @param ... Additional arguments (ignored)
#' @return Invisibly returns \code{x}.
#' @examples
#' print(summary(validate_domain(c("example.com", "-bad.com"))))
#' @export
print.punycoder_validation_summary <- function(x, ...) {
  # subset(), `[` and head() drop the counts, or keep them where they no longer
  # fit the rows (#43). An invalid domain has one code, so they fit
  # when the rows add up.
  if (!isTRUE(sum(x[["n"]]) == attr(x, "n_invalid", exact = TRUE))) {
    print.data.frame(x)
    return(invisible(x))
  }

  cat(sprintf(
    "Punycoder validation summary (strict = %s)\n", .validation_strict(x)
  ))
  cat(sprintf(
    "%s: %s valid, %s invalid\n",
    .fmt_domain_count(attr(x, "n", exact = TRUE)),
    .fmt_count(attr(x, "n_valid", exact = TRUE)),
    .fmt_count(attr(x, "n_invalid", exact = TRUE))
  ))
  cat("\n")

  if (nrow(x) == 0L) {
    cat("No errors.\n")
    return(invisible(x))
  }

  display <- data.frame(
    error_code = x$error_code,
    n = .fmt_count(x$n),
    stringsAsFactors = FALSE
  )
  print.data.frame(display, row.names = FALSE, right = FALSE)

  invisible(x)
}
