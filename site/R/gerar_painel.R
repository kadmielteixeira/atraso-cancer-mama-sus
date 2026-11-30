# site/R/gerar_painel.R — dados do painel (D50): fora do município, distância mediana, hospitais de destino e centroides.
# Uso (da raiz): Rscript site/R/gerar_painel.R   (depois de site/R/gerar_dados.R e gerar_mapas.R)
# Pasta local dos dados (não publicada): variável DATASUS_MAMA_DADOS. Regras de proteção de D47 e D50.
suppressPackageStartupMessages({ library(data.table); library(arrow); library(jsonlite) })
RAIZ <- Sys.getenv("DATASUS_MAMA_DADOS", "dados_datasus"); stopifnot(dir.exists(RAIZ))
OUT <- "site/dados"; MIN <- 10
gravar <- function(x, nome) { fwrite(x, file.path(OUT, paste0(nome, ".csv"))); cat(sprintf("%-26s %7d linhas\n", nome, nrow(x))) }
PER <- function(a) fcase(a <= 2013, "2009–2013", a <= 2018, "2014–2018", a <= 2021, "2019–2021", default = "2022–2025")

# ------------------------------------------------ base individual (só em memória)
co <- as.data.table(read_parquet(file.path(RAIZ, "coorte_pacientes.parquet"), col_select = c("cns", "mun_res", "cnes", "ano_diag", "mais_60d", "fora_municipio", "pop_principal")))[pop_principal == TRUE]
b <- as.data.table(read_parquet(file.path(RAIZ, "ml", "base_modelagem.parquet"), col_select = c("cns", "dist_km", "regiao_res")))
co <- merge(co, b, by = "cns"); stopifnot(nrow(co) == 259421)
rs <- fread(file.path(RAIZ, "ml", "poshoc", "mapa_regiao_saude.csv"), colClasses = "character")
co <- merge(co, rs[, .(mun_res = r6, rs = regsaud)], by = "mun_res", all.x = TRUE)
UFS <- data.table(uf = c("RO","AC","AM","RR","PA","AP","TO","MA","PI","CE","RN","PB","PE","AL","SE","BA","MG","ES","RJ","SP","PR","SC","RS","MS","MT","GO","DF"),
                  uf_cod = c(11:17, 21:29, 31:33, 35, 41:43, 50:53))
UFS[, regiao := fcase(uf_cod < 20, "Norte", uf_cod < 30, "Nordeste", uf_cod < 40, "Sudeste", uf_cod < 50, "Sul", default = "Centro-Oeste")]
co[, uf_cod := as.integer(substr(mun_res, 1, 2))]; co[is.na(rs), rs := paste0(uf_cod, "999")]
co <- merge(co, UFS[, .(uf_cod, uf, regiao)], by = "uf_cod"); co[, `:=`(periodo = PER(ano_diag), BR = "BR", fora = as.integer(fora_municipio == 1))]
stopifnot(nrow(co) == 259421)

# ------------------------------------------------ células publicadas de atraso (D47): só elas podem receber o "fora"
geo <- fread(file.path(OUT, "geo_resumo.csv"), colClasses = c(geo = "character", pai = "character"))[tipo == "Todos" & fin == "Todos" & var == "Todos"]
mun <- fread(file.path(OUT, "municipios.csv"), colClasses = c(cod_mun = "character", rs = "character"))[tipo == "Todos" & fin == "Todos"]
pub_atraso <- rbind(geo[suprimido == 0, .(nivel, geo, periodo)], mun[, .(nivel = "MUN", geo = cod_mun, periodo)])
pub_atraso[, pub := TRUE]

# ------------------------------------------------ indicador "fora do município" com R2/R3/R4
NIV <- list(BR = c("BR", NA), REG = c("regiao", "BR"), UF = c("uf", "regiao"), RS = c("rs", "uf"), MUN = c("mun_res", "rs"))
cel <- rbindlist(lapply(names(NIV), function(nv) { g <- NIV[[nv]][1]; p <- NIV[[nv]][2]
  by <- c(g, if (!is.na(p)) p)
  a <- rbind(co[, .(n = .N, k = sum(fora), dmed = as.numeric(median(dist_km[fora == 1], na.rm = TRUE))), by = c(by, "periodo")],
             co[, .(n = .N, k = sum(fora), dmed = as.numeric(median(dist_km[fora == 1], na.rm = TRUE)), periodo = "Total"), by = by])
  setnames(a, g, "geo"); if (!is.na(p)) setnames(a, p, "pai") else a[, pai := NA_character_]
  a[, nivel := nv] }), use.names = TRUE)
cel[nivel == "REG", pai := "BR"]
cel <- merge(cel, pub_atraso, by = c("nivel", "geo", "periodo"), all.x = TRUE)
cel[, id := .I][, sup := is.na(pub) | n < MIN | k < MIN | (n - k) < MIN]
ch <- function(f, p, chave) { pp <- p[, c(chave, "id"), with = FALSE]; setnames(pp, "id", "pid"); merge(f[, c(chave, "id"), with = FALSE], pp, by = chave)[, .(pid, cid = id)] }
R <- list()
for (nv in c("REG", "UF", "RS", "MUN")) { pn <- c(REG = "BR", UF = "REG", RS = "UF", MUN = "RS")[[nv]]
  f <- cel[nivel == nv][, gp := pai]; p <- cel[nivel == pn][, gp := geo]; R[[length(R) + 1]] <- ch(f, p, c("gp", "periodo")) }
R[[length(R) + 1]] <- ch(cel[periodo != "Total"], cel[periodo == "Total"], c("nivel", "geo"))
R <- unique(rbindlist(R))
it <- 0
repeat { it <- it + 1
  x <- merge(merge(R, cel[, .(cid = id, n, k, sup)], by = "cid"), cel[, .(pid = id, psup = sup)], by = "pid")[psup == FALSE]
  a <- x[, .(ns = sum(sup), nS = sum(n[sup]), kS = sum(k[sup])), by = pid][ns > 0 & (ns == 1 | nS < MIN | kS < MIN | (nS - kS) < MIN)]
  if (!nrow(a)) break
  cand <- x[pid %in% a$pid & sup == FALSE][order(n)][, .SD[1], by = pid]
  cel[id %in% c(cand$cid, setdiff(a$pid, cand$pid)), sup := TRUE]
  stopifnot(it < 200) }
x <- merge(merge(R, cel[, .(cid = id, n, k, sup)], by = "cid"), cel[, .(pid = id, psup = sup)], by = "pid")[psup == FALSE]
stopifnot(nrow(x[, .(ns = sum(sup), nS = sum(n[sup]), kS = sum(k[sup])), by = pid][ns > 0 & (ns == 1 | nS < MIN | kS < MIN | (nS - kS) < MIN)]) == 0)
cel[, `:=`(fora_pct = fifelse(sup, NA_real_, round(100 * k / n, 1)), dist_med = fifelse(sup, NA_real_, round(dmed)))]
cat("Fora do município: células", nrow(cel), "| publicadas", sum(!cel$sup), "| R4 em", it, "iterações\n")

# ------------------------------------------------ tabelas do painel
pg <- merge(geo[suprimido == 0, .(nivel, geo, rotulo, pai, periodo, n, pct, ic_inf, ic_sup, mediana)],
            cel[nivel != "MUN", .(nivel, geo, periodo, fora_pct, dist_med)], by = c("nivel", "geo", "periodo"), all.x = TRUE)
gravar(pg[order(nivel, geo, periodo)], "painel_geo")
pm <- merge(mun[, .(cod_mun, periodo, n, pct, ic_inf, ic_sup, mediana, pct_eb)],
            cel[nivel == "MUN", .(cod_mun = geo, periodo, fora_pct, dist_med)], by = c("cod_mun", "periodo"), all.x = TRUE)
gravar(pm[order(cod_mun, periodo)], "painel_municipios")

# ------------------------------------------------ hospitais de destino (período total), D50
fl <- co[!is.na(cnes), .(n = .N, k = sum(mais_60d)), by = .(mun_res, cnes)]
tm <- co[, .(nT = .N, kT = sum(mais_60d)), by = mun_res]; th <- co[!is.na(cnes), .(nH = .N, kH = sum(mais_60d)), by = cnes]
fl[, pub := n >= MIN & k >= MIN & (n - k) >= MIN]
fl[pub == TRUE, rk := frank(-n, ties.method = "first"), by = mun_res]; fl[pub == TRUE & rk > 3, pub := FALSE]   # no máximo 3 por município
resto_ok <- function(n, k) n == 0 | (n >= MIN & k >= MIN & (n - k) >= MIN)
it <- 0
repeat { it <- it + 1; mud <- FALSE
  rm_ <- merge(fl[pub == TRUE, .(np = sum(n), kp = sum(k)), by = mun_res], tm, by = "mun_res")[!resto_ok(nT - np, kT - kp)]
  if (nrow(rm_)) { dr <- fl[pub == TRUE & mun_res %in% rm_$mun_res][order(n)][, .SD[1], by = mun_res]; fl[dr, on = .(mun_res, cnes), pub := FALSE]; mud <- TRUE }
  rh <- merge(fl[pub == TRUE, .(np = sum(n), kp = sum(k)), by = cnes], th, by = "cnes")[!resto_ok(nH - np, kH - kp)]
  if (nrow(rh)) { dr <- fl[pub == TRUE & cnes %in% rh$cnes][order(n)][, .SD[1], by = cnes]; fl[dr, on = .(mun_res, cnes), pub := FALSE]; mud <- TRUE }
  if (!mud) break; stopifnot(it < 500) }
# o total do município também tem de estar publicado (senão o fluxo revelaria o total)
mtot <- mun[periodo == "Total", .(mun_res = cod_mun)]
dest <- fl[pub == TRUE & mun_res %in% mtot$mun_res, .(cod_mun = mun_res, cnes, n, pct = round(100 * k / n, 1))]
cat("Fluxos publicados:", nrow(dest), "em", uniqueN(dest$cod_mun), "municípios | iterações:", it, "\n")

# nomes dos estabelecimentos (instituições) pela API pública de dados abertos do CNES, com cache
cache <- file.path(RAIZ, "cnes_nomes_api.csv")
precisa <- unique(c(dest$cnes, fread(file.path(OUT, "hospitais.csv"), colClasses = c(cnes = "character"))$cnes))
nomes <- if (file.exists(cache)) fread(cache, colClasses = "character") else data.table(cnes = character(), nome = character())
falta <- setdiff(precisa, nomes$cnes)
for (c in falta) { r <- tryCatch(fromJSON(sprintf("https://apidadosabertos.saude.gov.br/cnes/estabelecimentos/%s", as.integer(c))), error = function(e) NULL)
  nm <- if (!is.null(r) && !is.null(r$nome_fantasia)) r$nome_fantasia else NA_character_
  nomes <- rbind(nomes, data.table(cnes = c, nome = nm)); Sys.sleep(0.15) }
fwrite(nomes, cache)
nomes <- nomes[cnes %in% precisa & !is.na(nome)]
nomes[, nome := tools::toTitleCase(tolower(nome))]
cat("Nomes do CNES obtidos:", nrow(nomes), "de", length(precisa), "\n")
gravar(nomes[order(cnes), .(cnes, nome_estab = nome)], "cnes_nomes")
gravar(merge(dest, nomes, by = "cnes", all.x = TRUE)[order(cod_mun, -n), .(cod_mun, cnes, nome_estab = nome, n, pct)], "painel_destinos")

# ------------------------------------------------ centroides (geografia pública) + região de saúde
ce <- as.data.table(read_parquet(file.path(RAIZ, "ml", "centroides_municipios_2022.parquet")))
ce <- merge(ce[, .(cod_mun = cod6, nome_mun = nome, uf, lon = round(lon, 3), lat = round(lat, 3))], rs[, .(cod_mun = r6, rs = regsaud, nome_rs)], by = "cod_mun", all.x = TRUE)
gravar(ce[order(cod_mun)], "painel_centroides")
