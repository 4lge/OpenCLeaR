.PHONY: RdFiles source vignettes vignette-intro vignette-mcmc doxygen site reference site-clean vignettes-pdf test

VIGNETTE_RMDS  := $(wildcard vignettes/*.Rmd)
VIGNETTE_HTMLS := $(patsubst vignettes/%.Rmd,inst/doc/%.html,$(VIGNETTE_RMDS))
ARCH_TAG  := $(shell Rscript -e 'cat(paste0(R.version$$platform, "-", R.version$$major, ".", strsplit(R.version$$minor, "\\.")[[1]][1]))')
LOCAL_LIB := $(CURDIR)/.local_lib/$(ARCH_TAG)




all:

clean:
	rm -f src/*.o src/*.so src/*~
	rm -f src/backend/src/*.so src/backend/src/*.o src/backend/src/*~
	rm -rf src/backend/lib 
	rm -f inst/bin/ocl*
	# Delete local artifacts in vignettes/
	rm -rf vignettes/.cl_cache
	rm -f README.html

build-clean: 
	rm -rf src/backend/build

dist-clean: clean
	rm -f vignettes/*log vignettes/*tex vignettes/*zip vignettes/*bak vignettes/*cl vignettes/*cpp 
	find . -name \*SFConflict\* -delete
	find . -name \*.orig -delete
	find . -name \*.rej -delete
	find . -name \*.o -delete
	find . -name \*.a -delete
	find . -name \*.obj -delete
	find . -name \*.so -delete
	find . -name \*.dll -delete
	find . -name \*.dylib -delete
	find . -name \*~ -delete
	rm -rf 	src/backend/CMakeFiles/ 
	rm -rf 	.cl_cache
	rm -rf 	inst/tinytest/.cl_cache
	rm -rf inst/include/*
	rm -rf inst/tinytest/.cl_cache
	rm -f src/backend/CMakeCache.txt
	rm -f src/backend/CMakeFiles/
	rm -f vignettes/*.html vignettes/*.R
	#rm -rf inst/doc/doxygen
	rm -rf src/backend/lib \
  src/backend/OpenCL_CLHPP-prefix/ \
  src/backend/OpenCL_Headers-prefix/ \
  src/backend/build/ \
  src/backend/lib/ \
	vignettes/OpenCLeaR-Overview.md \
	vignettes/OpenCLeaR-Overview.log
	rm -rf $(CURDIR)/.local_lib


NAMESPACE: NAMESPACE.in src/RcppExports.cpp
	cp NAMESPACE.in NAMESPACE
	@echo "Starting Roxygen delete process..."
	LD_LIBRARY_PATH="$(PWD)/src:$(PWD)/inst/lib:$(PWD)/src/backend/build:$(LD_LIBRARY_PATH)" Rscript -e "pkgload::load_all('.'); if (file.exists('NAMESPACE')) file.remove('NAMESPACE'); roxygen2::roxygenise(package.dir = '.',roclets='namespace')"

src/RcppExports.cpp: src/*.cpp 
	@echo " Starting Rcpp::compileAttributes()..."
	Rscript -e "Rcpp::compileAttributes()"

RdFiles: src/RcppExports.cpp dist-clean
	@echo "Generate Rd documentation via Roxygen2 with temporary LD_LIBRARY_PATH..."
	LD_LIBRARY_PATH="$(PWD)/src:$(PWD)/inst/lib:$(PWD)/src/backend/build:$(LD_LIBRARY_PATH)" Rscript -e "roxygen2::roxygenise(package.dir = '.', roclets='rd')"


# Builds all vignettes (uses the pattern rule below)
vignettes: $(VIGNETTE_HTMLS)

# Convenient short names for individual computers
vignette-intro: inst/doc/OpenCLeaR_Introduction_Vignette.html
vignette-mcmc: inst/doc/OpenCLeaR_MCMC_Vignette.html
vignette-geostat: inst/doc/OpenCLeaR_Geostatistics_Vignette.html
vignette-diffusion: inst/doc/OpenCLeaR_Diffusion_Vignette.html
vignette-white: inst/doc/OpenCLeaR_Whitepaper_Vignette.html

# Pattern rule: builds exactly ONE vignette from vignettes/<name>.Rmd
inst/doc/%.html: vignettes/%.Rmd $(LOCAL_LIB)/.installed 
	mkdir -p inst/doc
	@echo "Processing vignette: $*..."
	R_LIBS=$(LOCAL_LIB) Rscript -e "rmarkdown::render('$<', output_format='html_document', output_dir='inst/doc')"
	R_LIBS=$(LOCAL_LIB) Rscript -e "knitr::purl('$<', output=file.path('inst/doc', '$*.R'))"
	@title=$$(grep -m 1 "^title:" "$<" | sed -E 's/^title:[[:space:]]*["'\'']?(.*)["'\'']?/\1/' || echo "$*"); \
	[ -z "$$title" ] && title="$*"; \
	echo "%\\VignetteIndexEntry{$$title}" > inst/doc/$*.html.asis; \
	echo "%\\VignetteEngine{knitr::rmarkdown}" >> inst/doc/$*.html.asis; \
	echo "%\\VignetteEncoding{UTF-8}" >> inst/doc/$*.html.asis


# Convenient short names for individual pdf vignettes
vignette-intro-pdf: inst/doc/OpenCLeaR_Introduction_Vignette.pdf
vignette-mcmc-pdf: inst/doc/OpenCLeaR_MCMC_Vignette.pdf
vignette-geostat-pdf: inst/doc/OpenCLeaR_Geostatistics_Vignette.pdf
vignette-diffusion-pdf: inst/doc/OpenCLeaR_Diffusion_Vignette.pdf
vignette-white-pdf: inst/doc/OpenCLeaR_Whitepaper_Vignette.pdf

inst/doc/%.pdf: vignettes/%.Rmd $(LOCAL_LIB)/.installed 
	mkdir -p inst/doc
	@echo "Processing pdf vignette: $*..."
	R_LIBS=$(LOCAL_LIB) Rscript -e "rmarkdown::render('$<', output_format='pdf_document', output_dir='inst/doc')"

vignettes-pdf:
	mkdir -p /tmp/openclear-pdfs
	for f in vignettes/*.Rmd; do \
		R_LIBS=$(LOCAL_LIB) Rscript -e "rmarkdown::render('$$f', output_format='pdf_document', output_dir='/tmp/openclear-pdfs')"; \
	done

# Target for Doxygen documentation:
# Only builds the Doxygen documentation (for R package & docs/)
doxygen:
	@echo "Generating OpenCL C documentation via Doxygen..."
	mkdir -p inst/doc/doxygen docs/doxygen
	doxygen Doxyfile
	rm -rf docs/doxygen/*
	cp -r inst/doc/doxygen/html/* docs/doxygen/

# Builds the complete website (R reference + vignettes + OpenCL documentation)
site:
	@echo "Building pkgdown website (using prebuilt vignettes)..."
	Rscript -e "pkgdown::init_site(); pkgdown::build_home(); pkgdown::build_reference()"
	mkdir -p docs/articles
	cp inst/doc/*.html docs/articles/
	$(MAKE) doxygen

site-clean:
	@echo "Cleaning pkgdown website..."
	Rscript -e "pkgdown::clean_site(force = TRUE)"

# rebuild reference page
reference:
	Rscript -e "pkgdown::build_reference(new_process = FALSE)"

# Builds the source package (.tar.gz) directly via devtools in the parent directory (..)
# vignettes=TRUE ensures that devtools builds the vignettes cleanly and generates the index.
source: build-clean vignettes doxygen
	if [ -f /opt/intel/oneapi/setvars.sh ]; then \
		. /opt/intel/oneapi/setvars.sh; \
	fi; \
	Rscript -e "devtools::build(pkg = '.', path = '..', vignettes = FALSE)"

cleanchars:
	perl -i -pe 's/[^\x00-\x7F]//g' R/OpenCLeaR-package.R R/debug.R R/nmath.R

PKG_SRCS := DESCRIPTION NAMESPACE $(wildcard R/*.R) $(wildcard src/*.cpp src/*.hpp) $(wildcard inst/kernel/* inst/interface/* inst/include/*)

$(LOCAL_LIB)/.installed: $(PKG_SRCS) 
	@if [ ! -d src/backend/lib/OpenCL-Headers ]; then \
		rm -rf src/backend/build; \
	fi
	mkdir -p $(LOCAL_LIB)
	R CMD INSTALL --no-multiarch -l $(LOCAL_LIB) .
	@touch $@

install-local: $(LOCAL_LIB)/.installed

test: install-local
	@echo "Running tinytest suite against local build..."
	R_LIBS=$(LOCAL_LIB) Rscript -e "tinytest::test_package('OpenCLeaR', lib.loc = '$(LOCAL_LIB)')"

test-%: install-local
	@echo "Running tinytest matching '$*' against local build..."
	R_LIBS=$(LOCAL_LIB) Rscript -e 'files <- Sys.glob("inst/tinytest/test-*$**.R"); if (length(files) == 0L) stop("No test files matching: $*"); res <- lapply(files, tinytest::run_test_file); if (any(vapply(res, function(x) any(!as.logical(x)), logical(1L)))) quit(status = 1L)'

