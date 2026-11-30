# 00_setup.R - instala as dependências do projeto (uma vez) e grava o renv.lock.
# Rodar da raiz do projeto:  Rscript R/00_setup.R
# R 4.3.0 + Rtools43 (Windows). Biblioteca do renv fora do OneDrive (ver .Renviron).

options(repos = c(CRAN = "https://cloud.r-project.org"),
        pkgType = "binary", install.packages.compile.from.source = "never")

pacotes_cran <- c(
  "curl",        # FTP do DATASUS
  "data.table",  # manipulação de dados
  "arrow",       # parquet
  "survival", "ggsurvfit",       # Kaplan-Meier / log-rank
  "forecast",                    # SARIMA
  "ggplot2",
  "xgboost", "ranger", "kernlab", "tidymodels",  # ML (XGBoost, RF, SVM)
  "shapviz", "fastshap",                         # SHAP
  "ps", "gridExtra", "zoo", "scales",            # memória, painéis, séries
  "duckdb", "DBI",                               # agregação fora da memória
  "sf", "geobr", "lme4", "Matrix", "mice", "fpc", "clustMixType"   # ML: distâncias, multinível, MICE, clusters
)
renv::install(pacotes_cran, prompt = FALSE)

# read.dbc foi arquivado no CRAN; compila a última versão arquivada (exige Rtools)
con <- url("https://cloud.r-project.org/src/contrib/Archive/read.dbc/")
html <- readLines(con, warn = FALSE); close(con)
versoes <- regmatches(html, regexpr("read[.]dbc_[0-9.]+[.]tar[.]gz", html))
ultima <- sub("read[.]dbc_(.*)[.]tar[.]gz", "\\1", tail(versoes, 1))
message("read.dbc: versões arquivadas = ", paste(versoes, collapse = ", "))
renv::install(paste0("read.dbc@", ultima), type = "source", prompt = FALSE)

renv::snapshot(packages = c(pacotes_cran, "read.dbc", "renv"), prompt = FALSE)
