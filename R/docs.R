#' Open the OpenCL C Kernel API Documentation
#'
#' Opens the Doxygen-generated HTML reference for the underlying OpenCL C
#' mathematical, statistical, and linear algebra library (`libkernel.cl`)
#' in the default web browser.
#'
#' @return Invisibly returns the file path to the `index.html` documentation
#'   page, or stops with an informative error if the documentation was not
#'   built before package installation.
#' @export
#' @examples
#' \dontrun{
#' open_cl_docs()
#' }
open_cl_docs <- function() {
  doc_path <- system.file("doc", "doxygen", "html", "index.html", package = "OpenCLeaR")
  if (!nzchar(doc_path) || !file.exists(doc_path)) {
    stop(
      "OpenCL C API documentation not found. Please run `make doxygen` before building/installing the package.",
      call. = FALSE
    )
  }
  utils::browseURL(doc_path)
  invisible(doc_path)
}
