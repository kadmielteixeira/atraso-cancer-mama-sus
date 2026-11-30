# 03_distancias.R - distância (km) entre os centroides do município de residência e do município do
# estabelecimento, para cada par presente na coorte.
# Fonte: malha municipal do IBGE, ano 2022, via geobr::read_municipality (dados redistribuídos pelo IPEA).
# Centroide: sf::st_centroid sobre a malha original (geometria esférica, s2). Distância geodésica (s2).
# Códigos do SIA têm 6 dígitos (IBGE sem dígito verificador): o casamento usa os 6 primeiros dígitos.
# Uso (da raiz): Rscript ml/03_distancias.R <saida>
source("R/funcoes.R")
suppressPackageStartupMessages(library(sf))
saida <- commandArgs(TRUE)[1]
dir.create(file.path(saida, "ml"), showWarnings = FALSE)
ANO_MALHA <- 2022
arq_cent <- file.path(saida, "ml", sprintf("centroides_municipios_%d.parquet", ANO_MALHA))
if (!file.exists(arq_cent)) {
  mun <- geobr::read_municipality(code_muni = "all", year = ANO_MALHA, simplified = FALSE, showProgress = FALSE)
  sf_use_s2(TRUE)
  cen <- suppressWarnings(st_centroid(st_transform(mun, 4326)))
  xy <- st_coordinates(cen)
  ct <- data.table(code_muni7 = as.character(mun$code_muni), cod6 = substr(as.character(mun$code_muni), 1, 6),
                   nome = mun$name_muni, uf = mun$abbrev_state, lon = xy[, 1], lat = xy[, 2])
  arrow::write_parquet(ct, arq_cent)
}
ct <- as.data.table(arrow::read_parquet(arq_cent))
cat(sprintf("Malha IBGE %d (geobr %s): %d municípios\n", ANO_MALHA, packageVersion("geobr"), nrow(ct)))

pac <- as.data.table(arrow::read_parquet(file.path(saida, "coorte_pacientes.parquet"), col_select = c("cns", "mun_res", "mun_est", "pop_principal")))
norm6 <- function(x) { x <- substr(x, 1, 6); fifelse(startsWith(x, "53"), "530010", x) }   # DF = município único (Brasília)
pares <- unique(pac[, .(r = norm6(mun_res), e = norm6(mun_est))])
pares[ct, `:=`(lon_r = i.lon, lat_r = i.lat), on = .(r = cod6)]
pares[ct, `:=`(lon_e = i.lon, lat_e = i.lat), on = .(e = cod6)]
ok <- pares[!is.na(lon_r) & !is.na(lon_e)]
pr <- st_as_sf(ok, coords = c("lon_r", "lat_r"), crs = 4326); pe <- st_as_sf(ok, coords = c("lon_e", "lat_e"), crs = 4326)
ok[, dist_km := as.numeric(st_distance(pr, pe, by_element = TRUE)) / 1000]
pares <- merge(pares[, .(r, e)], ok[, .(r, e, dist_km)], by = c("r", "e"), all.x = TRUE)
arrow::write_parquet(pares, file.path(saida, "ml", "distancias_pares.parquet"))
cat(sprintf("Pares residência-estabelecimento: %s | sem centroide: %s\n", br(nrow(pares)), br(pares[is.na(dist_km), .N])))
cat("Códigos sem correspondência na malha (residência/estabelecimento):\n")
print(head(pares[is.na(dist_km), .N, by = .(r, e)][order(-N)], 10))
pac[, `:=`(r = norm6(mun_res), e = norm6(mun_est))][pares, dist_km := i.dist_km, on = .(r, e)]
cat("Distância na coorte principal (km):\n"); print(summary(pac[pop_principal == 1, dist_km]))
cat(sprintf("Mesmo município: distância = 0 em %s dos pares iguais\n", pct(pac[r == e, mean(dist_km == 0, na.rm = TRUE)])))
