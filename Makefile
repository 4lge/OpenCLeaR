.PHONY: RdFiles source vignettes vignette-intro vignette-mcmc doxygen site reference site-clean vignettes-pdf test deploy check-cran base-images docker-images docker-check-gcc16 docker-check-asan

PKG_NAME := $(shell grep -m 1 "^Package:" DESCRIPTION | awk '{print $$2}')
PKG_VER  := $(shell grep -m 1 "^Version:" DESCRIPTION | awk '{print $$2}')
PKG_TAR  := ../$(PKG_NAME)_$(PKG_VER).tar.gz

BASE_GCC16 := r-cran-base-gcc16
BASE_ASAN  := r-cran-base-asan

VIGNETTE_RMDS  := $(wildcard vignettes/*.Rmd)
VIGNETTE_HTMLS := $(patsubst vignettes/%.Rmd,vignettes/%.html,$(VIGNETTE_RMDS))
VIGNETTE_PDFS := $(patsubst vignettes/%.Rmd,vignettes/%.pdf,$(VIGNETTE_RMDS))

ARCH_TAG  := $(shell Rscript -e 'cat(paste0(R.version$$platform, "-", R.version$$major, ".", strsplit(R.version$$minor, "\\.")[[1]][1]))')
LOCAL_LIB := $(CURDIR)/.local_lib/$(ARCH_TAG)

CPP_SRCS := $(filter-out src/RcppExports.cpp, $(wildcard src/*.cpp))

LOCAL_SRCS := DESCRIPTION NAMESPACE.in configure configure.win \
              $(wildcard R/*.R) \
              $(CPP_SRCS) src/RcppExports.cpp $(wildcard src/*.hpp) \
              src/Makevars.win src/cleanup \
              src/backend/CMakeLists.txt \
              $(wildcard src/backend/cmake/*.cmake) \
              $(wildcard src/backend/include/backend/*.hpp) \
              $(wildcard src/backend/src/*.cpp src/backend/src/internal/*.hpp) \
              $(wildcard inst/kernel/*.cl inst/interface/*.cpp)

PKG_SRCS := $(LOCAL_SRCS:NAMESPACE.in=NAMESPACE) \
            LICENSE LICENSE.note NEWS.md README.md \
            configure configure.win \
            $(wildcard R/*.R) \
            $(wildcard man/*.Rd) $(wildcard man/figures/*) \
            $(CPP_SRCS) src/RcppExports.cpp $(wildcard src/*.hpp) \
            src/Makevars.win src/cleanup \
            src/backend/CMakeLists.txt \
            $(wildcard src/backend/cmake/*.cmake) \
            $(wildcard src/backend/include/backend/*.hpp) \
            $(wildcard src/backend/src/*.cpp src/backend/src/internal/*.hpp) \
            $(wildcard inst/kernel/*.cl inst/interface/*.cpp) \
            $(wildcard inst/examples/*.R) \
            $(wildcard tests/*.R inst/tinytest/*.R) \
            $(wildcard tools/*.R) \
            $(wildcard inst/doxygen/html/* inst/doxygen/html/search/*) \
            $(VIGNETTE_HTMLS) $(patsubst %.html,%.html.asis,$(VIGNETTE_HTMLS))


all:


# Build documentation, vignettes, website and the CRAN .tar.gz in the correct order
deploy: src/RcppExports.cpp NAMESPACE RdFiles vignettes doxygen site source
	@echo "=================================================================="
	@echo "Deploy build complete!"
	@echo "1. Source tarball is ready in: ../"
	@echo "2. Updated files for Git commit: vignettes/, inst/doxygen/, docs/, man/, NAMESPACE"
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
	rm -rf src/backend/lib \
  src/backend/OpenCL_CLHPP-prefix/ \
  src/backend/OpenCL_Headers-prefix/ \
  src/backend/build/ \
  src/backend/lib/ \
	vignettes/OpenCLeaR-Overview.md \
	vignettes/OpenCLeaR-Overview.log
	rm -rf $(CURDIR)/.local_lib


NAMESPACE: NAMESPACE.in $(wildcard R/*.R) src/RcppExports.cpp
	cp NAMESPACE.in NAMESPACE
	@echo "Starting Roxygen namespace generation..."
	R_LIBS=$(LOCAL_LIB) Rscript -e "if (file.exists('NAMESPACE')) file.remove('NAMESPACE'); roxygen2::roxygenise(package.dir = '.', roclets = 'namespace', load_code = 'source')"

src/RcppExports.cpp: $(CPP_SRCS)
	@echo " Starting Rcpp::compileAttributes()..."
	@[ -f NAMESPACE ] || cp NAMESPACE.in NAMESPACE
	Rscript -e "Rcpp::compileAttributes()"
	@grep -q "R_forceSymbols" src/RcppExports.cpp || \
		perl -i -pe 's/R_useDynamicSymbols\(dll, FALSE\);/R_useDynamicSymbols(dll, FALSE);\n    R_forceSymbols(dll, TRUE);/' src/RcppExports.cpp

RdFiles: src/RcppExports.cpp $(LOCAL_LIB)/.installed
	@echo "Generate Rd documentation via Roxygen2..."
	LD_LIBRARY_PATH="$(PWD)/src:$(PWD)/inst/lib:$(PWD)/src/backend/build:$(LD_LIBRARY_PATH)" R_LIBS=$(LOCAL_LIB) Rscript -e "roxygen2::roxygenise(package.dir = '.', roclets='rd')"


# Builds all vignettes (uses the pattern rule below)
vignettes: $(VIGNETTE_HTMLS)

# Convenient short names for individual computers
vignette-intro: vignettes/OpenCLeaR_Introduction_Vignette.html
vignette-mcmc: vignettes/OpenCLeaR_MCMC_Vignette.html
vignette-geostat: vignettes/OpenCLeaR_Geostatistics_Vignette.html
vignette-diffusion: vignettes/OpenCLeaR_Diffusion_Vignette.html
vignette-white: vignettes/OpenCLeaR_Whitepaper_Vignette.html

# Pattern rule: builds in vignettes/ (for R CMD build & git/CI)
vignettes/%.html: vignettes/%.Rmd | $(LOCAL_LIB)/.installed
	@echo "Processing vignette: $*..."
	R_LIBS=$(LOCAL_LIB) Rscript -e "rmarkdown::render('$<', output_format='rmarkdown::html_vignette', output_dir='vignettes')"
	@title=$$(grep -m 1 "^title:" "$<" | sed -E 's/^title:[[:space:]]*["'\'']?(.*)["'\'']?/\1/' || echo "$*"); \
	[ -z "$$title" ] && title="$*"; \
	{ \
	  echo "<!--"; \
	  echo "%\\VignetteIndexEntry{$$title}"; \
	  echo "%\\VignetteEngine{R.rsp::asis}"; \
	  echo "%\\VignetteEncoding{UTF-8}"; \
	  echo "-->"; \
	  cat "vignettes/$*.html"; \
	} > "vignettes/$*.html.asis"

# Convenient short names for individual pdf vignettes
vignette-intro-pdf: vignettes/OpenCLeaR_Introduction_Vignette.pdf
vignette-mcmc-pdf: vignettes/OpenCLeaR_MCMC_Vignette.pdf
vignette-geostat-pdf: vignettes/OpenCLeaR_Geostatistics_Vignette.pdf
vignette-diffusion-pdf: vignettes/OpenCLeaR_Diffusion_Vignette.pdf
vignette-white-pdf: vignettes/OpenCLeaR_Whitepaper_Vignette.pdf

vignettes/%.pdf: vignettes/%.Rmd | $(LOCAL_LIB)/.installed 
	mkdir -p vignettes
	@echo "Processing pdf vignette: $*..."
	R_LIBS=$(LOCAL_LIB) Rscript -e "rmarkdown::render('$<', output_format='pdf_document', output_dir='vignettes')"

vignettes-pdf: $(VIGNETTE_PDFS)

# Target for Doxygen documentation:
# Only builds the Doxygen documentation (for R package & docs/)
doxygen:
	@echo "Generating OpenCL C documentation via Doxygen..."
	mkdir -p inst/doxygen docs/doxygen
	doxygen Doxyfile
	rm -rf docs/doxygen/*
	cp -r inst/doxygen/html/* docs/doxygen/

# Builds the complete website (R reference + vignettes + OpenCL documentation)
site: $(LOCAL_LIB)/.installed
	@echo "Building pkgdown website (using prebuilt vignettes)..."
	R_LIBS=$(LOCAL_LIB) Rscript -e "pkgdown::init_site(); pkgdown::build_home(); pkgdown::build_reference(devel = FALSE)"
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
 $(PKG_TAR): $(PKG_SRCS)
	$(MAKE) build-clean
	@touch vignettes/*.html.asis
	if [ -f /opt/intel/oneapi/setvars.sh ]; then \
		. /opt/intel/oneapi/setvars.sh; \
	fi; \
	R CMD build --no-manual . && mv $(PKG_NAME)_$(PKG_VER).tar.gz ..

source: $(PKG_TAR)

cleanchars:
	perl -i -pe 's/[^\x00-\x7F]//g' R/OpenCLeaR-package.R R/debug.R R/nmath.R


$(LOCAL_LIB)/.installed: $(LOCAL_SRCS)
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

inst/tinytest/%: ;

test-%: install-local
	@echo "Running tinytest matching '$*' against local build..."
	R_LIBS=$(LOCAL_LIB) Rscript -e 'files <- Sys.glob("inst/tinytest/test-*$**.R"); if (length(files) == 0L) stop("No test files matching: $*"); res <- lapply(files, tinytest::run_test_file); if (any(vapply(res, function(x) any(!as.logical(x)), logical(1L)))) quit(status = 1L)'

# Checks the built source tarball under CRAN conditions
check-cran: source
	@echo "=================================================================="
	@echo "Running R CMD check --as-cran on $(PKG_TAR)..."
	@echo "=================================================================="
	_R_CHECK_FORCE_SUGGESTS_=false R CMD check --as-cran --no-manual $(PKG_TAR)

# Builds the common base images (reusable in other packages)
base-images:
	docker build -t $(BASE_GCC16) -f Dockerfile.base.gcc16 .
	docker build -t $(BASE_ASAN)  -f Dockerfile.base.asan .

# Builds the package-specific attachments (only builds base images if they don't already exist)
docker-images:
	@docker image inspect $(BASE_GCC16) >/dev/null 2>&1 || $(MAKE) base-images
	@docker image inspect $(BASE_ASAN)  >/dev/null 2>&1 || $(MAKE) base-images
	docker build -t openclear-check-gcc16 -f Dockerfile.gcc16 .
	docker build -t openclear-check-asan  -f Dockerfile.asan .

docker-check-gcc16: source
	@echo "=================================================================="
	@echo "Running R CMD check --as-cran (GCC 16) on $(PKG_TAR)..."
	@echo "=================================================================="
	docker run --rm -e _R_CHECK_FORCE_SUGGESTS_=false -v "$(CURDIR)/..":/pkg -w /pkg openclear-check-gcc16 \
		R CMD check --as-cran --no-manual $(notdir $(PKG_TAR))

# ASAN/UBSAN-Check in GCC-ASAN container without pdftex vignette rebuild, (Fedoras pdftex crashes with LD_PRELOAD)
docker-check-asan: source
	@echo "=================================================================="
	@echo "Running R CMD check --as-cran (ASAN) on $(PKG_TAR)..."
	@echo "=================================================================="
	docker run --rm --cap-add SYS_PTRACE -e _R_CHECK_FORCE_SUGGESTS_=false -v "$(CURDIR)/..":/pkg -w /pkg openclear-check-asan \
		R CMD check --as-cran --no-manual --no-build-vignettes $(notdir $(PKG_TAR))


clean-conflicts:
	find . -name '*SFConflict*' -delete

