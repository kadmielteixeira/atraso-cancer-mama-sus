# site/R/gerar_mapas.R — malhas simplificadas (geobr/IBGE) em GeoJSON para os mapas do site.
# Uso (da raiz): Rscript site/R/gerar_mapas.R
# O GeoJSON é escrito diretamente (jsonlite), com 3 casas decimais, porque o gravador do GDAL alterava as geometrias.
suppressPackageStartupMessages({ library(sf); library(geobr); library(data.table); library(jsonlite) })
OUT <- "site/dados/geo"; dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
CACHE <- file.path(Sys.getenv("DATASUS_MAMA_DADOS", tempdir()), "geobr"); dir.create(CACHE, recursive = TRUE, showWarnings = FALSE)
sf_use_s2(FALSE); options(timeout = 300)

# geometria -> MULTIPOLYGON válido (descarta linhas e pontos que a validação possa gerar)
so_poligonos <- function(g) {
  s <- st_make_valid(st_sfc(g, crs = 4326))
  if (st_geometry_type(s) == "GEOMETRYCOLLECTION") s <- st_union(st_collection_extract(s, "POLYGON"))
  if (st_geometry_type(s) %in% c("POLYGON", "MULTIPOLYGON")) st_cast(s, "MULTIPOLYGON")[[1]] else NULL
}
salvar <- function(x, arq, tol, props) {
  x <- st_simplify(st_transform(x, 4326), preserveTopology = TRUE, dTolerance = tol)
  feats <- lapply(seq_len(nrow(x)), function(i) {
    g <- so_poligonos(st_geometry(x)[[i]]); if (is.null(g)) return(NULL)
    coords <- lapply(g, function(p) lapply(p, function(r) round(unclass(r)[, 1:2, drop = FALSE], 3)))
    list(type = "Feature", properties = as.list(st_drop_geometry(x)[i, props, drop = FALSE]),
         geometry = list(type = "MultiPolygon", coordinates = coords))
  })
  feats <- Filter(Negate(is.null), feats)
  f <- file.path(OUT, arq)
  writeLines(toJSON(list(type = "FeatureCollection", features = feats), auto_unbox = TRUE, digits = NA), f, useBytes = TRUE)
  cat(arq, length(feats), "feições,", round(file.size(f) / 1e6, 2), "MB\n")
}

uf <- read_state(year = 2020, simplified = TRUE, showProgress = FALSE)
salvar(uf, "ufs.geojson", 0.02, c("abbrev_state", "name_state"))

# municípios 2022: arquivos oficiais do geobr (IPEA) por UF, com nova tentativa; o download interno do pacote falhava
urls <- geobr:::select_metadata(geography = "municipality", year = 2022, simplified = TRUE)$download_path
mu <- do.call(rbind, lapply(urls, function(u) { f <- file.path(CACHE, basename(u))
  for (i in 1:8) { if (file.exists(f) && file.size(f) > 1e4) break
    try(download.file(u, f, mode = "wb", quiet = TRUE, method = if (i %% 2) "libcurl" else "curl"), silent = TRUE); if (!file.exists(f) || file.size(f) < 1e4) Sys.sleep(5) }
  stopifnot(file.exists(f)); st_read(f, quiet = TRUE) }))
stopifnot(nrow(mu) > 5500)
mu$cod_mun <- substr(as.character(mu$code_muni), 1, 6)
salvar(mu, "municipios.geojson", 0.025, c("cod_mun", "name_muni", "abbrev_state"))
fwrite(st_drop_geometry(mu)[, c("cod_mun", "name_muni", "abbrev_state")], "site/dados/municipios_nomes.csv")
