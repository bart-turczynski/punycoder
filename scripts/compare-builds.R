#!/usr/bin/env Rscript
# compare-builds: does a change to the native code change any answer (#17)?
#
#   Rscript scripts/compare-builds.R gate
#     One of the merge gate's base_gates (.fleet-ci.yml). When src/, configure,
#     NAMESPACE, code in R/ or a DESCRIPTION field the build reads changed, it
#     builds the merge base with origin/main and the pushed commit, asks both
#     the same questions and compares the answers. The gate passes the merge
#     base's files, the commit messages since and a folder to write to; there is
#     no git in it.
#   Rscript scripts/compare-builds.R capture <library> <inputs.rds> <out.rds>
#     The answers of one installed build. Writes the inputs when they do not
#     exist yet, so run the build before the change first.
#   Rscript scripts/compare-builds.R diff <old.rds> <new.rds> [<list.tsv>]
#     The differences between two captures, and the trailer for them.
#
# A difference is exit status 1 and says "this changed", not "this is wrong".
# When it is intended, say so in the commit that makes it, with the trailer the
# script prints:
#
#   Changed-answers: <how many> <digest of the list>
#
# The digest covers every difference since the merge base, so one more
# difference, or another answer, is refused again. Put it in the branch's last
# commit, and take it from the gate: the answers of the libidn2 backend depend
# on the libidn2 there. It counts on a line of its own anywhere in a message, so
# don't paste one that is not meant. A fault that both builds share shows no
# difference: the test suite is the check on right and wrong.
#
# A merge base that no longer builds, or can't answer, fails the gate, and no
# trailer helps. The branch that repairs it takes base_gates out of
# .fleet-ci.yml, and the next one puts it back. The maintainer decides that.
#
# Not covered: a C locale, latin1 and unmarked input, speed, a function's
# behavior on bad arguments, and what macOS alone does, such as its locales.

run <- function(command, args, ...) {
  status <- system2(command, args, ...)
  if (!identical(as.integer(status), 0L)) {
    stop("failed: ", command, " ", paste(args, collapse = " "), call. = FALSE)
  }
}

script_path <- function() {
  file <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  file <- sub("^--file=", "", file[[1L]])
  # Rscript writes a space in the path like this.
  normalizePath(gsub("~+~", " ", file, fixed = TRUE))
}

# --- Inputs ------------------------------------------------------------------

# One script, or a mix that some rule is about, per pool.
pools <- list(
  latin = 97:122, ldh = c(97:122, 48:57, 45), accents = 0xC0:0x17F,
  greek = 0x391:0x3C9, cyrillic = 0x410:0x44F, hebrew = 0x5D0:0x5EA,
  arabic = 0x621:0x64A, arabic_digits = c(0x660:0x669, 0x628:0x63A),
  joiners = c(0x915:0x939, 0x94D, 0x200C, 0x200D, 0x93E),
  joining = c(0x200C, 0x200C, 0x10ACD, 0x626:0x62A),
  jamo = 0x1100:0x11FF, hangul = 0xAC00:0xAC80, han = 0x4E00:0x4F00,
  marks = c(101, 97, 0x300:0x330), bidi = c(0x5D0:0x5D5, 48:50, 45, 46),
  mapped = c(65:90, 0xDF, 0x3C2), dots = c(95, 43, 32, 33, 37, 0x3002, 0xFF0E),
  emoji = 0x1F600:0x1F640
)

random_label <- function() {
  # Short labels, and labels around the 63-octet limit.
  size <- sample(c(1:12, 57:66), 1L, prob = c(rep(6, 12), rep(1, 10)))
  pool <- pools[[sample(length(pools), 1L)]]
  if (runif(1) < 0.35) pool <- c(pool, pools[[sample(length(pools), 1L)]])
  intToUtf8(sample(pool, size, TRUE))
}

random_host <- function(i) {
  size <- sample(c(1L, 2L, 3L, 6L), 1L, prob = c(3, 5, 3, 1))
  labels <- vapply(seq_len(size), function(j) random_label(), "")
  paste0(paste(labels, collapse = "."), if (runif(1) < 0.08) ".")
}

# One character of each name replaced, past the "xn--" prefix.
damage <- function(x) {
  at <- pmax(5, floor(runif(length(x)) * nchar(x)))
  substr(x, at, at) <- sample(c(letters, 0:9, "-", "A", "_"), length(x), TRUE)
  x
}

# Needs punycoder attached, for the encoded names and the corpus files.
make_inputs <- function() {
  set.seed(20261225)
  helper <- file.path(dirname(script_path()), "..", "tests", "testthat")
  corpus <- new.env()
  # The helper finds its files with this function of testthat.
  corpus$test_path <- function(...) file.path(helper, ...)
  sys.source(file.path(helper, "helper-idna.R"), corpus)
  corpus <- unlist(lapply(unicode_versions(), corpus$idna_v2_corpus))

  hosts <- vapply(seq_len(30000L), random_host, "")
  encoded <- vapply(seq_len(10000L), function(i) random_label(), "")
  encoded <- puny_encode(paste0(encoded, ".com"), strict = FALSE)
  encoded <- unique(encoded[!is.na(encoded) & startsWith(encoded, "xn--")])
  sizes <- c(60:70, 250:256, 1018:1026, 16380:16386)
  long <- unlist(lapply(sizes, function(n) {
    c(strrep("a", n), paste0("\u00e9", strrep("a", n)), strrep("\u4e00", n),
      paste0("xn--", strrep("a", n)), strrep("a.", n %/% 2L),
      strrep("\u00e9.", n %/% 12L))
  }))
  urls <- paste0(sample(hosts, 300L),
                 sample(c("/", "?a", "#b", ":80", "@x"), 300L, TRUE))
  ill_formed <- c("\xc3.example", "a\xff.example", "\xc0\xaf.example",
                  "\xed\xa0\x80.example", "xn--\xe4\xb8.example")
  Encoding(ill_formed) <- "UTF-8"
  names <- c(
    corpus, hosts, encoded, damage(sample(encoded, 6000L, TRUE)),
    chartr("abcdefghijklmnopqrstuvwxyz", "ABCDEFGHIJKLMNOPQRSTUVWXYZ",
           sample(encoded, 2000L, TRUE)),
    long, urls,
    paste0(c("http://", "//", "mailto:"), "a.example"), "", ".", "..", NA,
    ill_formed
  )
  c(list(names = unique(enc2utf8(names))), point_names())
}

# Names that show every property host_normalize() reads of a code point.
# Between "a" and "b" a point shows its mapping and status; every point of a
# plane in use is asked that. The other places show the rest: whether it is a
# combining mark or a virama, its decomposition and combining class, its
# Bidi_Class as far as a rule tells classes apart, and its joining type. They
# leave out the large blocks of ideographs and Hangul syllables, whose points
# all have the same properties.
# "b" before the acute accent, not "a": the two don't compose, so a changed
# combining class shows as another order.
point_names <- function() {
  points <- c(1:0xD7FF, 0xE000:0x3FFFF, 0xE0000:0xE01EF)
  alike <- c(0x3400:0x9FFF, 0xAC00:0xD7A3, 0x17000:0x18CFF, 0x20000:0x3FFFF)
  places <- c(
    "_b.example", "a_\u200D.example",
    "_\u0301\u0327b.example", "b\u0301_b.example",
    "\u05D0_\u05D0.example", "\u05D0_.example", "\u05D01_\u05D0.example",
    "a_b.\u05D0", "a_.\u05D0", "a-_.\u05D0",
    "_\u200C\u0628.example", "\u0628_\u200C\u0628.example",
    "\u0628\u200C_.example"
  )
  put <- function(place, points) {
    around <- strsplit(place, "_", fixed = TRUE)[[1L]]
    paste0(around[[1L]], intToUtf8(points, multiple = TRUE), around[[2L]])
  }
  list(points = put("a_b.example", points),
       places = unlist(lapply(places, put, setdiff(points, alike))))
}

# --- Answers -----------------------------------------------------------------

# Answers to one set of questions: a list of tables, one answer per question.
answered <- function(asked, answers) {
  list(asked = as.character(asked), answers = lapply(answers, as.character))
}

flags <- expand.grid(h = c(TRUE, FALSE), s = c(TRUE, FALSE), d = c(TRUE, FALSE))

# host_normalize() at every version, under the given rows of `flags`.
normalize_answers <- function(x, settings) {
  out <- list()
  for (version in unicode_versions()) {
    for (i in settings) {
      f <- flags[i, ]
      key <- sprintf("host_normalize %s hyphens=%s std3=%s dns=%s", version,
                     f$h, f$s, f$d)
      out[[key]] <- host_normalize(x, f$h, f$s, f$d, version)
    }
  }
  out
}

uncapped_answers <- function(x) {
  versions <- unicode_versions()
  names(versions) <- paste("host_normalize", versions, "uncapped")
  lapply(versions, function(version) {
    host_normalize(x, FALSE, FALSE, FALSE, version, cap_label_length = FALSE)
  })
}

validate_answers <- function(x) {
  out <- list()
  for (strict in c(TRUE, FALSE)) {
    v <- validate_domain(x, strict = strict)
    text <- function(l) vapply(l, paste, "", collapse = ";")
    out[[paste0("validate_domain strict=", strict)]] <- paste(
      v$valid, text(v$error_codes), text(v$errors), sep = " | "
    )
  }
  # Not in builds from before the argument (#50).
  if ("idna2008" %in% names(formals(validate_domain))) {
    v <- validate_domain(x, strict = TRUE, idna2008 = TRUE)
    out[["validate_domain idna2008=TRUE"]] <- vapply(
      v$error_codes, paste, "", collapse = ";"
    )
  }
  out
}

codec_answers <- function(x) {
  decoded <- suppressWarnings(puny_decode(x, strict = FALSE))
  list(
    `puny_encode strict=FALSE` = suppressWarnings(
      puny_encode(x, strict = FALSE)
    ),
    `puny_decode strict=FALSE` = decoded,
    `puny_decode encoding` = Encoding(decoded),
    `is_punycode` = is_punycode(x),
    `is_idn` = is_idn(x)
  )
}

# Strict mode stops at the first bad name, so each name goes in alone.
strict_answers <- function(x) {
  alone <- function(f) {
    suppressWarnings(vapply(x, function(name) {
      tryCatch(f(name, strict = TRUE), error = conditionMessage)
    }, "", USE.NAMES = FALSE))
  }
  list(`puny_encode strict=TRUE` = alone(puny_encode),
       `puny_decode strict=TRUE` = alone(puny_decode))
}

# Each Punycode backend on its own: puny_encode() and puny_decode() show only
# the one this machine prefers, and Windows builds have the other. The error
# text is part of the answer.
backend_answer <- function(r, backend) {
  error <- r[[paste0(backend, "_error")]]
  # Before #18 the error stood in the answer's place, marked like this.
  if (is.null(error)) return(r[[backend]])
  ifelse(is.na(error), r[[backend]], paste("__ERROR__:", error))
}

backend_answers <- function(x) {
  out <- list()
  for (mode in c("encode_domain", "decode_domain")) {
    for (strict in c(TRUE, FALSE)) {
      r <- punycoder:::.compare_backends(x, mode, strict)
      for (backend in c("fallback", if (r$available) "libidn2")) {
        key <- sprintf("%s %s strict=%s", backend, mode, strict)
        out[[key]] <- backend_answer(r, backend)
      }
    }
  }
  out
}

all_answers <- function(input) {
  x <- input$names
  # One at a time is slow, so a sample.
  some <- x[seq(1L, length(x), length.out = 4000L)]
  # The URL check has not always been behind the backends' hook.
  no_url <- x[!grepl("[/?#@:]", x, useBytes = TRUE)]
  profile <- normalization_profile_info()
  names(profile) <- paste0("normalization_profile_info()$", names(profile))
  list(
    answered(x, c(list(host_normalize = host_normalize(x)),
                  normalize_answers(x, seq_len(nrow(flags))),
                  uncapped_answers(x), validate_answers(x), codec_answers(x))),
    # At the strictest and the loosest setting; the settings change no rule
    # that the other places are there for.
    answered(input$points,
             c(normalize_answers(input$points, c(1L, nrow(flags))),
               validate_answers(input$points))),
    answered(input$places, normalize_answers(input$places, 1L)),
    answered(some, strict_answers(some)),
    answered(no_url, backend_answers(no_url)),
    # A table per column, so that a new column is no difference in the others.
    answered("", as.list(profile))
  )
}

count <- function(sets) {
  format(sum(lengths(lapply(sets, function(set) unlist(set$answers)))),
         big.mark = ",")
}

capture <- function(library, inputs, out) {
  .libPaths(c(library, .libPaths()))
  library("punycoder", lib.loc = library, character.only = TRUE)
  if (!file.exists(inputs)) saveRDS(make_inputs(), inputs, compress = FALSE)
  input <- readRDS(inputs)
  sets <- all_answers(input)
  saveRDS(sets, out, compress = FALSE)
  cat(length(input$names), "names and",
      length(input$points) + length(input$places),
      "for single code points,", count(sets), "answers\n")
}

# --- Differences -------------------------------------------------------------

# NULL when the two answers to a table are the same.
table_differences <- function(table, asked, old, new) {
  if (is.null(new)) {
    return(data.frame(table = table, asked = NA, old = "present",
                      new = "missing"))
  }
  if (length(old) != length(asked) || length(new) != length(asked)) {
    stop(table, ": not one answer per question", call. = FALSE)
  }
  same <- ifelse(is.na(old) | is.na(new), is.na(old) & is.na(new), old == new)
  if (all(same)) return(NULL)
  quoted <- function(x) encodeString(x[!same], quote = "\"")
  data.frame(table = table, asked = quoted(asked), old = quoted(old),
             new = quoted(new))
}

set_differences <- function(old, new) {
  if (!identical(old$asked, new$asked)) {
    stop("the two captures were asked about different names", call. = FALSE)
  }
  extra <- setdiff(names(new$answers), names(old$answers))
  if (length(extra)) {
    cat("only the new build answers:", toString(extra), "\n")
  }
  found <- lapply(names(old$answers), function(table) {
    table_differences(table, old$asked, old$answers[[table]],
                      new$answers[[table]])
  })
  # A new version or column is no change. A backend that the old build lacked
  # is: nothing of it was compared.
  backend <- grep("^libidn2 ", extra, value = TRUE)
  if (length(backend)) {
    found <- c(found, list(data.frame(table = backend, asked = NA,
                                      old = "missing", new = "present")))
  }
  do.call(rbind, found)
}

write_list <- function(found, file) {
  lines <- enc2utf8(do.call(paste, c(unname(found), sep = "\t")))
  writeLines(lines, file, useBytes = TRUE)
  paste(nrow(found), substr(tools::md5sum(file), 1L, 12L))
}

trailer <- function(value) paste("Changed-answers:", value)

# "" without a difference, else the value of the Changed-answers trailer.
report <- function(old, new, file) {
  old <- readRDS(old)
  found <- do.call(rbind, Map(set_differences, old, readRDS(new)))
  if (is.null(found)) {
    cat("no differences in", count(old), "answers\n")
    return("")
  }
  value <- write_list(found, file)
  for (table in unique(found$table)) {
    rows <- found[found$table == table, ]
    cat("DIFFERS:", table, nrow(rows), "\n")
    rows <- utils::head(rows, 3L)
    cat(sprintf("    %s: %s -> %s\n", rows$asked, rows$old, rows$new),
        sep = "")
  }
  cat(nrow(found), "differences; all of them in", basename(file), "\n")
  cat("If they are intended, add this trailer to a commit:\n",
      trailer(value), "\n", sep = "")
  value
}

# --- The gate ----------------------------------------------------------------

build <- function(from, dir) {
  tree <- file.path(dir, "tree")
  lib <- file.path(dir, "lib")
  dir.create(tree, recursive = TRUE)
  dir.create(lib)
  # A copy: the merge base's folder is read-only, and a build writes to it.
  parts <- list.files(from, all.files = TRUE, no.. = TRUE, full.names = TRUE)
  if (!all(file.copy(parts, tree, recursive = TRUE, copy.date = TRUE))) {
    stop("could not copy ", from, call. = FALSE)
  }
  log <- file.path(dir, "install.log")
  tryCatch(
    run(file.path(R.home("bin"), "R"),
        c("CMD", "INSTALL", "--no-docs", "--no-test-load", "--no-byte-compile",
          "-l", shQuote(lib), shQuote(tree)),
        stdout = log, stderr = log, env = "MAKEFLAGS=-j4"),
    error = function(e) {
      writeLines(utils::tail(readLines(log), 30L))
      stop(e)
    }
  )
  lib
}

# What a file means to the build. Comments and blank lines in R/, such as
# roxygen's, mean nothing to it, and neither do a new version or author.
meaning <- function(path) {
  if (grepl("[.][Rr]$", path)) {
    return(as.list(parse(path, keep.source = FALSE, encoding = "UTF-8")))
  }
  if (basename(path) == "DESCRIPTION") {
    fields <- c("Depends", "Imports", "LinkingTo", "SystemRequirements",
                "Encoding", "Collate", "LazyData", "ByteCompile")
    return(read.dcf(path, fields))
  }
  unname(tools::md5sum(path))
}

same_code <- function(base, head) {
  files <- function(tree) {
    inside <- function(dir) {
      file.path(dir, list.files(file.path(tree, dir), recursive = TRUE,
                                all.files = TRUE))
    }
    top <- c("DESCRIPTION", "NAMESPACE", "configure")
    c(inside("src"), inside("R"), top[file.exists(file.path(tree, top))])
  }
  setequal(files(base), files(head)) &&
    all(vapply(files(head), function(file) {
      identical(meaning(file.path(base, file)), meaning(file.path(head, file)))
    }, NA))
}

needed <- function(variable) {
  value <- Sys.getenv(variable)
  if (!nzchar(value)) {
    stop(variable, " is not set: this mode runs as one of the gate's ",
         "base_gates (.fleet-ci.yml)", call. = FALSE)
  }
  value
}

gate <- function() {
  script <- script_path()
  head <- normalizePath(".")
  base <- needed("FLEET_GATE_BASE_TREE")
  messages <- readLines(needed("FLEET_GATE_BASE_MESSAGES"), warn = FALSE,
                        encoding = "UTF-8")
  kept <- file.path(needed("FLEET_GATE_ARTIFACTS"), "compare-builds.tsv")
  if (same_code(base, head)) {
    cat("src/, configure, NAMESPACE, the code in R/ and what the build reads",
        "of DESCRIPTION are the merge base's: nothing to compare\n")
    return(0L)
  }
  work <- tempfile("compare-builds-")
  dir.create(work)
  on.exit(unlink(work, recursive = TRUE))
  file <- function(name) file.path(work, name)
  for (side in c("old", "new")) {
    lib <- build(if (side == "old") base else head, file(side))
    run(file.path(R.home("bin"), "Rscript"),
        shQuote(c(script, "capture", lib, file("inputs.rds"),
                  file(paste0(side, ".rds")))))
  }
  # Without it in both builds half of the backends' answers would be missing and
  # nothing would differ. When only the old one lacks it, that is a difference.
  tables <- unlist(lapply(readRDS(file("new.rds")),
                          function(set) names(set$answers)))
  if (!any(startsWith(tables, "libidn2 "))) {
    stop("the new build has no libidn2 backend, so it was not compared",
         call. = FALSE)
  }
  value <- report(file("old.rds"), file("new.rds"), kept)
  if (!nzchar(value)) return(0L)
  if (trailer(value) %in% messages) {
    cat("listed as intended in a commit message\n")
    return(0L)
  }
  cat("Not listed as intended. Read the whole list first: the gate's last",
      "lines say where it keeps compare-builds.tsv.\n")
  1L
}

main <- function(args) {
  mode <- if (length(args)) args[[1L]] else ""
  if (mode == "gate" && length(args) == 1L) return(gate())
  if (mode == "capture" && length(args) == 4L) {
    capture(args[[2L]], args[[3L]], args[[4L]])
    return(0L)
  }
  if (mode == "diff" && length(args) %in% 3:4) {
    file <- if (length(args) == 4L) args[[4L]] else tempfile(fileext = ".tsv")
    return(as.integer(nzchar(report(args[[2L]], args[[3L]], file))))
  }
  stop("usage: compare-builds.R gate | capture <library> <inputs> <out> | ",
       "diff <old> <new> [<list>]", call. = FALSE)
}

quit(status = main(commandArgs(TRUE)))
