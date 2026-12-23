.PHONY: RdFiles source vignettes vignette-intro vignette-mcmc doxygen site reference site-clean vignettes-pdf test deploy check-cran vignettes-html vignettes-r vignettes-asis

PKG_NAME := $(shell grep -m 1 "^Package:" DESCRIPTION | awk '{print $$2}')
PKG_VER  := $(shell grep -m 1 "^Version:" DESCRIPTION | awk '{print $$2}')
PKG_TAR  := ../$(PKG_NAME)_$(PKG_VER).tar.gz

VIGNETTE_RMDS  := $(wildcard vignettes/*.Rmd)
VIGNETTE_HTMLS := $(patsubst vignettes/%.Rmd,vignettes/%.html,$(VIGNETTE_RMDS))
VIGNETTE_INST_HTMLS := $(patsubst vignettes/%.Rmd,inst/doc/%.html,$(VIGNETTE_RMDS))
VIGNETTE_INST_HTMLS_ASIS := $(patsubst vignettes/%.Rmd,inst/doc/%.html.asis,$(VIGNETTE_RMDS))
VIGNETTE_INST_RS := $(patsubst vignettes/%.Rmd,inst/doc/%.R,$(VIGNETTE_RMDS))
VIGNETTE_INST_HTMLS := $(patsubst vignettes/%.Rmd,inst/doc/%.html,$(VIGNETTE_RMDS))
VIGNETTE_PDFS := $(patsubst vignettes/%.Rmd,vignettes/%.pdf,$(VIGNETTE_RMDS))

ARCH_TAG  := $(shell Rscript -e 'cat(paste0(R.version$$platform, "-", R.version$$major, ".", strsplit(R.version$$minor, "\\.")[[1]][1]))')
LOCAL_LIB := $(CURDIR)/.local_lib/$(ARCH_TAG)

CPP_SRCS := $(filter-out src/RcppExports.cpp, $(wildcard src/*.cpp))
PKG_SRCS := DESCRIPTION NAMESPACE.in $(wildcard R/*.R) $(CPP_SRCS) src/RcppExports.cpp $(wildcard src/*.hpp) $(wildcard inst/kernel/* inst/interface/* inst/include/*)


all:


# Build documentation, vignettes, website and the CRAN .tar.gz in the correct order
deploy: src/RcppExports.cpp NAMESPACE RdFiles vignettes doxygen site source
	@echo "=================================================================="
	@echo "Deploy build complete!"
	@echo "1. Source tarball is ready in: ../"
	@echo "2. Updated files for Git commit: inst/doc/, docs/, man/, NAMESPACE"
	@echo "=================================================================="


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
	#rm -rf inst/doc/doxygen
	rm -rf src/backend/lib \
  src/backend/OpenCL_CLHPP-prefix/ \
  src/backend/OpenCL_Headers-prefix/ \
  src/backend/build/ \
  src/backend/lib/ \
	vignettes/OpenCLeaR-Overview.md \
	vignettes/OpenCLeaR-Overview.log
	rm -rf $(CURDIR)/.local_lib


NAMESPACE: NAMESPACE.in src/RcppExports.cpp $(LOCAL_LIB)/.installed
	cp NAMESPACE.in NAMESPACE
	@echo "Starting Roxygen namespace generation..."
	R_LIBS=$(LOCAL_LIB) Rscript -e "if (file.exists('NAMESPACE')) file.remove('NAMESPACE'); roxygen2::roxygenise(package.dir = '.', roclets='namespace')"

src/RcppExports.cpp: $(CPP_SRCS)
	@echo " Starting Rcpp::compileAttributes()..."
	Rscript -e "Rcpp::compileAttributes()"

RdFiles: src/RcppExports.cpp $(LOCAL_LIB)/.installed
	@echo "Generate Rd documentation via Roxygen2..."
	LD_LIBRARY_PATH="$(PWD)/src:$(PWD)/inst/lib:$(PWD)/src/backend/build:$(LD_LIBRARY_PATH)" R_LIBS=$(LOCAL_LIB) Rscript -e "roxygen2::roxygenise(package.dir = '.', roclets='rd')"


# Builds all vignettes (uses the pattern rule below)
vignettes: $(VIGNETTE_HTMLS)
vignettes-html: $(VIGNETTE_INST_HTMLS)
vignettes-r: $(VIGNETTE_INST_RS)
vignettes-asis: $(VIGNETTE_INST_HTMLS_ASIS)
vignettes-install: vignettes-html vignettes-asis

# Convenient short names for individual computers
vignette-intro: vignettes/OpenCLeaR_Introduction_Vignette.html
vignette-mcmc: vignettes/OpenCLeaR_MCMC_Vignette.html
vignette-geostat: vignettes/OpenCLeaR_Geostatistics_Vignette.html
vignette-diffusion: vignettes/OpenCLeaR_Diffusion_Vignette.html
vignette-white: vignettes/OpenCLeaR_Whitepaper_Vignette.html

# Pattern rule: builds in vignettes/ (for R CMD build) AND copies to inst/doc/ (for git/CI)
vignettes/%.html: vignettes/%.Rmd $(LOCAL_LIB)/.installed
	@echo "Processing vignette: $*..."
	R_LIBS=$(LOCAL_LIB) Rscript -e "rmarkdown::render('$<', output_format='rmarkdown::html_vignette', output_dir='vignettes')"
	@title=$$(grep -m 1 "^title:" "$<" | sed -E 's/^title:[[:space:]]*["'\'']?(.*)["'\'']?/\1/' || echo "$*"); \
	[ -z "$$title" ] && title="$*"; \
	echo "%\\VignetteIndexEntry{$$title}" > vignettes/$*.html.asis; \
	echo "%\\VignetteEngine{R.rsp::asis}" >> vignettes/$*.html.asis; \
	echo "%\\VignetteEncoding{UTF-8}" >> vignettes/$*.html.asis

inst/doc/%.html: vignettes/%.html
	cp vignettes/$*.html inst/doc/

inst/doc/%.html.asis: vignettes/%.html.asis
	cp vignettes/$*.html.asis inst/doc/

inst/doc/%.R: vignettes/%.R
	cp vignettes/$*.R inst/doc/

# Convenient short names for individual pdf vignettes
vignette-intro-pdf: vignettes/OpenCLeaR_Introduction_Vignette.pdf
vignette-mcmc-pdf: vignettes/OpenCLeaR_MCMC_Vignette.pdf
vignette-geostat-pdf: vignettes/OpenCLeaR_Geostatistics_Vignette.pdf
vignette-diffusion-pdf: vignettes/OpenCLeaR_Diffusion_Vignette.pdf
vignette-white-pdf: vignettes/OpenCLeaR_Whitepaper_Vignette.pdf

vignettes/%.pdf: vignettes/%.Rmd $(LOCAL_LIB)/.installed 
	mkdir -p vignettes
	@echo "Processing pdf vignette: $*..."
	R_LIBS=$(LOCAL_LIB) Rscript -e "rmarkdown::render('$<', output_format='pdf_document', output_dir='vignettes')"

vignettes-pdf: $(VIGNETTE_PDFS)

# Target for Doxygen documentation:
# Only builds the Doxygen documentation (for R package & docs/)
doxygen:
	@echo "Generating OpenCL C documentation via Doxygen..."
	mkdir -p inst/doc/doxygen docs/doxygen
	doxygen Doxyfile
	rm -rf docs/doxygen/*
	cp -r inst/doc/doxygen/html/* docs/doxygen/

# Builds the complete website (R reference + vignettes + OpenCL documentation)
site: $(LOCAL_LIB)/.installed
	@echo "Building pkgdown website (using prebuilt vignettes)..."
	R_LIBS=$(LOCAL_LIB) Rscript -e "pkgdown::init_site(); pkgdown::build_home(); pkgdown::build_reference()"
	mkdir -p docs/articles
	cp vignettes/*.html docs/articles/
	$(MAKE) doxygen

site-clean:
	@echo "Cleaning pkgdown website..."
	Rscript -e "pkgdown::clean_site(force = TRUE)"

# rebuild reference page
reference:
	Rscript -e "pkgdown::build_reference(new_process = FALSE)"

# Builds the source package (.tar.gz) directly via devtools in the parent directory (..)
# vignettes=TRUE ensures that devtools builds the vignettes cleanly and generates the index.
source: build-clean
	if [ -f /opt/intel/oneapi/setvars.sh ]; then \
		. /opt/intel/oneapi/setvars.sh; \
	fi; \
	Rscript -e "devtools::build(pkg = '.', path = '..', vignettes = TRUE)"

cleanchars:
	perl -i -pe 's/[^\x00-\x7F]//g' R/OpenCLeaR-package.R R/debug.R R/nmath.R


$(LOCAL_LIB)/.installed: $(PKG_SRCS) 
	@if [ ! -d src/backend/lib/OpenCL-Headers/.git ]; then \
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

# Checks the built source tarball under CRAN conditions
check-cran: source
	@echo "=================================================================="
	@echo "Running R CMD check --as-cran on $(PKG_TAR)..."
	@echo "=================================================================="
	_R_CHECK_FORCE_SUGGESTS_=false R CMD check --as-cran --no-manual $(PKG_TAR)

