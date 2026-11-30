# 15_variaveis_poshoc.R - Parte 3 (PÓS-HOC; D38): calcula as novas variáveis exatamente como em ml/PREREGISTRO_POSHOC.md.
# Cada bloco é gravado em <saida>/ml/poshoc/<bloco>.parquet (chave: cns) e é pulado se já existir (idempotente).
# Nenhum modelo é ajustado aqui. Uso (da raiz): Rscript ml/15_variaveis_poshoc.R <saida>
source("ml/funcoes_ml.R")
suppressPackageStartupMessages(library(sf))
saida <- commandArgs(TRUE)[1]
dpo <- file.path(DIR_ML(saida), "poshoc"); dir.create(dpo, showWarnings = FALSE)
norm6 <- function(x) { x <- substr(x, 1, 6); fifelse(startsWith(x, "53"), "530010", x) }
arq <- function(n) file.path(dpo, paste0(n, ".parquet"))
feito <- function(n) { if (file.exists(arq(n))) { message("  já existe: ", n); TRUE } else FALSE }

base <- as.data.table(arrow::read_parquet(file.path(DIR_ML(saida), "base_modelagem.parquet"), col_select = c("cns", "cnes", "ano_diag", "mais_60d")))
coo <- as.data.table(arrow::read_parquet(file.path(saida, "coorte_pacientes.parquet"),
                                         col_select = c("cns", "cnes", "dt_diag", "dt_trat", "mun_res", "mun_est", "proc", "pop_principal", "mais_60d")))
coo[, `:=`(dt_diag = as.IDate(dt_diag), dt_trat = as.IDate(dt_trat), r6 = norm6(mun_res), e6 = norm6(mun_est))]
idx <- coo[base[, .(cns)], on = "cns"]            # pacientes-índice (população principal), com datas e município
stopifnot(nrow(idx) == nrow(base), !anyNA(idx$dt_diag))
treino_anos <- 2009:2018

# ------------------------------------------------------------------ Paciente: HER2 inferido
HER2 <- c("0304040185", "0304020419", "0304020427", "0304020435", "0304020443")
if (!feito("paciente")) {
  p <- idx[, .(cns, her2 = as.integer(proc %in% HER2))]
  arrow::write_parquet(p, arq("paciente")); print(p[, .(n = .N, pct_her2 = mean(her2))])
}

# contagem de eventos de um vetor ORDENADO 'x' em [a, b) para vetores a, b
conta <- function(x, a, b) findInterval(b - 1L, x) - findInterval(a - 1L, x)

# ------------------------------------------------------------------ Serviço: carga recente
if (!feito("servico_carga")) {
  inicios <- coo[!is.na(dt_trat), .(cnes, t = as.integer(dt_trat))][order(cnes, t)]
  ii <- idx[, .(cns, cnes, d = as.integer(dt_diag), ano = year(dt_diag))]
  res <- ii[, { x <- inicios[.BY, on = "cnes", t]; x <- x[!is.na(x)]
                .(cns, n3 = conta(x, d - 90L, d), n12 = conta(x, d - 365L, d)) }, by = cnes]
  res[, `:=`(carga = fifelse(n12 > 0, (n3 / 3) / (n12 / 12), 1), carga_sem_hist = as.integer(n12 == 0))]
  res <- merge(res, ii[, .(cns, ano)], by = "cns")[, janela_incompleta := as.integer(ano == 2009L)]
  arrow::write_parquet(res[, .(cns, carga, carga_sem_hist, janela_incompleta, n3, n12)], arq("servico_carga"))
  print(summary(res$carga)); print(res[, .(sem_hist = mean(carga_sem_hist), incompleta = mean(janela_incompleta))])
}

# ------------------------------------------------------------------ taxa histórica com encolhimento EB (hospital e região de saúde)
# janela: dt_diag_j em [d - 425, d - 60); prior beta por momentos em taxas grupo-ano do treino (n >= 10)
prior_beta <- function(k, n) { ok <- n >= 10; p <- k[ok] / n[ok]; m <- weighted.mean(p, n[ok])
  vb <- max(var(p) - mean(m * (1 - m) / n[ok]), 1e-6); s <- m * (1 - m) / vb - 1
  c(alfa = m * s, beta = (1 - m) * s, media = m) }
taxa_hist <- function(ref, ii, grupo) {   # ref: eventos (grupo, d, y) da população principal; ii: índices (cns, grupo, d)
  ref <- ref[order(get(grupo), d)]
  ref[, ano := year(as.IDate(d))]
  ga <- ref[ano %in% treino_anos, .(k = sum(y), n = .N), by = c(grupo, "ano")]
  pr <- prior_beta(ga$k, ga$n)
  out <- ii[, { r <- ref[.BY, on = grupo]; x <- r$d; cy <- c(0, cumsum(r$y))
               if (all(is.na(x))) { n <- rep(0L, .N); k <- rep(0, .N) } else {
                 lo <- findInterval(d - 425L - 1L, x); hi <- findInterval(d - 60L - 1L, x); n <- hi - lo; k <- cy[hi + 1] - cy[lo + 1] }
               .(cns, k = k, n = n) }, by = grupo]
  out[, `:=`(taxa = (k + pr[["alfa"]]) / (n + pr[["alfa"]] + pr[["beta"]]), sem_hist = as.integer(n == 0))]
  list(tab = out, prior = pr)
}
pp <- coo[pop_principal == TRUE, .(cns, cnes, r6, d = as.integer(dt_diag), y = as.integer(mais_60d))]
if (!feito("taxa_hosp")) {
  th <- taxa_hist(pp[, .(cnes, d, y)], idx[, .(cns, cnes, d = as.integer(dt_diag))], "cnes")
  arrow::write_parquet(th$tab[, .(cns, taxa_hosp = taxa, hosp_sem_hist = sem_hist, n_hist_hosp = n)], arq("taxa_hosp"))
  cat("Prior EB hospital (alfa, beta, média):", round(th$prior, 3), "\n"); print(summary(th$tab$taxa)); print(mean(th$tab$sem_hist))
  fwrite(as.data.table(as.list(th$prior)), file.path("ml/saidas", "poshoc_prior_hospital.csv"))
}

# ------------------------------------------------------------------ Território
# região de saúde oficial (TAB_CNES/CNV/{UF}_regsaud.cnv: região -> municípios)
mapa_rs <- function() {
  fs <- list.files(file.path(saida, "auxiliar", "TAB_CNES", "CNV"), pattern = "^[A-Z]{2}_regsaud\\.cnv$", full.names = TRUE, ignore.case = TRUE)
  fs <- fs[!grepl("mun", basename(fs), ignore.case = TRUE)]
  rbindlist(lapply(fs, function(f) { l <- iconv(readLines(f, warn = FALSE)[-1], "latin1", "UTF-8")
    m <- regmatches(l, regexec("^\\s*\\d+\\s+(\\d{5})\\s+(.*?)\\s+([0-9,\\-]+)\\s*$", l))
    rbindlist(lapply(m[lengths(m) == 4], function(x) {
      cods <- unlist(lapply(strsplit(x[4], ",")[[1]], function(c) if (grepl("-", c)) { a <- as.integer(strsplit(c, "-")[[1]]); as.character(seq(a[1], a[2])) } else c))
      data.table(regsaud = x[2], nome_rs = x[3], r6 = cods) })) }))
}
if (!feito("territorio")) {
  rs <- unique(mapa_rs(), by = "r6"); rs[startsWith(r6, "53"), r6 := "530010"]; rs <- unique(rs, by = "r6")
  cat("Mapa município -> região de saúde:", nrow(rs), "municípios,", uniqueN(rs$regsaud), "regiões\n")
  fwrite(rs, file.path(dpo, "mapa_regiao_saude.csv"))
  # população (POPTCU, ano anterior ao diagnóstico)
  dpop <- file.path(saida, "auxiliar", "POPTCU"); dir.create(dpop, showWarnings = FALSE)
  anos_ref <- sort(unique(idx$dt_diag |> year())) - 1L
  baixar_tenta <- function(dir, nome, destino, n = 8) { for (i in seq_len(n)) {   # o FTP do DATASUS oscila: novas tentativas
    ok <- tryCatch({ ftp_baixar(dir, nome, destino); TRUE }, error = function(e) { message("  tentativa ", i, ": ", conditionMessage(e)); FALSE })
    if (ok && file.exists(destino)) return(invisible(TRUE)); Sys.sleep(30 * i) }; stop("falha ao baixar ", nome) }
  pop <- rbindlist(lapply(anos_ref, function(a) { z <- file.path(dpop, sprintf("POPTBR%02d.zip", a %% 100))
    if (!file.exists(z)) baixar_tenta("/dissemin/publicos/IBGE/POPTCU", basename(z), z)
    nm <- unzip(z, list = TRUE)$Name; f <- nm[grepl(sprintf("^POPTBR%02d\\.dbf$", a %% 100), nm, ignore.case = TRUE)]
    unzip(z, files = f, exdir = dpop, overwrite = TRUE)
    x <- setDT(suppressMessages(foreign::read.dbf(file.path(dpop, f), as.is = TRUE)))
    cm <- grep("^MUNIC|^COD", names(x), value = TRUE)[1]; cp <- grep("^POP", names(x), value = TRUE)[1]
    x[, .(r6 = norm6(as.character(get(cm))), ano_ref = a, pop = as.numeric(get(cp)))][, .(pop = sum(pop)), by = .(r6, ano_ref)] }))
  cat("População: anos", range(pop$ano_ref), "| municípios/ano:", paste(range(pop[, .N, by = ano_ref]$N), collapse = "-"), "\n")
  # IDHM 2010 (ipeadata, série ADH_IDHM)
  r <- curl::curl_fetch_memory("http://www.ipeadata.gov.br/api/odata4/ValoresSerie(SERCODIGO='ADH_IDHM')")
  v <- as.data.table(jsonlite::fromJSON(rawToChar(r$content))$value)
  idhm <- v[NIVNOME == "Municípios" & substr(VALDATA, 1, 4) == "2010", .(r6 = norm6(TERCODIGO), idhm = VALVALOR)][, .(idhm = mean(idhm)), by = r6]
  fwrite(idhm, file.path(dpo, "idhm_2010_ipeadata.csv")); cat("IDHM 2010:", nrow(idhm), "municípios\n")
  # estabelecimentos habilitados em oncologia (CACON, UNACON, complexo hospitalar) por ano (dez.)
  hb <- rbindlist(lapply(list.files(file.path(saida, "cnes", "HB"), full.names = TRUE), function(f) as.data.table(arrow::read_parquet(f))), fill = TRUE)
  hb[, ano := 2000L + as.integer(substr(ARQUIVO, 5, 6))]
  hb[, ativo := is.na(CMPT_FIM) | CMPT_FIM == "" | CMPT_FIM >= paste0(ano, "12")]
  HABC <- c("1701", "1702", "1703", "1712", "1713", "1706", "1707", "1708", "1709", "1710", "1711", "1716")
  hab <- unique(hb[ativo == TRUE & SGRUPHAB %in% HABC, .(cnes = CNES, ano, m6 = norm6(CODUFMUN))])
  # distância ao município habilitado mais próximo
  ct <- as.data.table(arrow::read_parquet(file.path(DIR_ML(saida), "centroides_municipios_2022.parquet")))[, r6 := norm6(cod6)]
  ct <- unique(ct, by = "r6"); pts <- st_as_sf(ct, coords = c("lon", "lat"), crs = 4326)
  sf_use_s2(TRUE)
  dp <- rbindlist(lapply(sort(unique(hab$ano)), function(a) { m <- unique(hab[ano == a, m6]); j <- match(m, ct$r6); j <- j[!is.na(j)]
    D <- st_distance(pts, pts[j, ]); data.table(r6 = ct$r6, ano_ref = a, dist_prox = apply(matrix(as.numeric(D), nrow(ct)), 1, min) / 1000) }))
  # nº de habilitados na região de saúde de residência
  hab[rs, regsaud := i.regsaud, on = .(m6 = r6)]
  nrs <- hab[!is.na(regsaud), .(n_estab_rs = uniqueN(cnes)), by = .(regsaud, ano_ref = ano)]
  ter <- idx[, .(cns, r6, ano_ref = year(dt_diag) - 1L)]
  ter[pop, pop_mun := i.pop, on = .(r6, ano_ref)]
  ter[dp, dist_prox := i.dist_prox, on = .(r6, ano_ref)]
  ter[rs, regsaud := i.regsaud, on = "r6"]
  ter[nrs, n_estab_rs := i.n_estab_rs, on = .(regsaud, ano_ref)]
  ter[!is.na(regsaud) & is.na(n_estab_rs), n_estab_rs := 0L]
  ter[idhm, idhm := i.idhm, on = "r6"]
  cat("Faltantes no território (%):\n"); print(ter[, lapply(.SD, function(x) round(100 * mean(is.na(x)), 3)), .SDcols = c("pop_mun", "dist_prox", "regsaud", "n_estab_rs", "idhm")])
  arrow::write_parquet(ter[, .(cns, regsaud, pop_mun, dist_prox, n_estab_rs, idhm)], arq("territorio"))
}

# ------------------------------------------------------------------ taxa da região de saúde de residência (B+)
if (!feito("taxa_rs")) {
  rs <- fread(file.path(dpo, "mapa_regiao_saude.csv"), colClasses = "character")
  pr2 <- merge(pp, rs[, .(r6, regsaud)], by = "r6", all.x = TRUE)[!is.na(regsaud)]
  ter <- as.data.table(arrow::read_parquet(arq("territorio")))
  ii <- merge(idx[, .(cns, d = as.integer(dt_diag))], ter[, .(cns, regsaud)], by = "cns")
  ii_ok <- ii[!is.na(regsaud)]
  trs <- taxa_hist(pr2[, .(regsaud, d, y)], ii_ok, "regsaud")
  out <- merge(ii[, .(cns)], trs$tab[, .(cns, taxa_rs = taxa, rs_sem_hist = sem_hist, n_hist_rs = n)], by = "cns", all.x = TRUE)
  out[is.na(taxa_rs), `:=`(taxa_rs = trs$prior[["media"]], rs_sem_hist = 1L, n_hist_rs = 0L)]
  arrow::write_parquet(out, arq("taxa_rs"))
  cat("Prior EB região de saúde:", round(trs$prior, 3), "\n"); print(summary(out$taxa_rs)); print(mean(out$rs_sem_hist))
  fwrite(as.data.table(as.list(trs$prior)), file.path("ml/saidas", "poshoc_prior_regiao_saude.csv"))
}

# ------------------------------------------------------------------ Serviço: oncologistas clínicos (CNES-PF) - precisa do download completo
ONC_CLIN <- c("225121", "2231F6", "223145")
fpf <- list.files(file.path(saida, "cnes", "PF"), pattern = "parquet$", full.names = TRUE)
if (!feito("servico_onc")) {
  if (length(fpf) < 459) { message(sprintf("  CNES-PF incompleto (%d de 459): bloco servico_onc fica para depois", length(fpf))) } else {
    pf <- rbindlist(lapply(fpf, function(f) as.data.table(arrow::read_parquet(f, col_select = c("CNES", "CBO", "CNS_PROF", "ARQUIVO")))))
    pf[, ano := 2000L + as.integer(substr(ARQUIVO, 5, 6))]
    onc <- pf[CBO %in% ONC_CLIN, .(n_onc = uniqueN(CNS_PROF)), by = .(cnes = CNES, ano)]
    print(onc[, .(estab = .N, onc_total = sum(n_onc)), keyby = ano])
    ini <- coo[!is.na(dt_trat), .(n_ini = .N), by = .(cnes, ano = year(dt_trat))]
    ii <- idx[, .(cns, cnes, ano_ref = year(dt_diag) - 1L)]
    ii[onc, n_onc := i.n_onc, on = .(cnes, ano_ref = ano)][is.na(n_onc), n_onc := 0L]
    ii[ini, n_ini := i.n_ini, on = .(cnes, ano_ref = ano)][is.na(n_ini), n_ini := 0L]
    ii[, `:=`(pac_por_onc = fifelse(n_onc > 0, n_ini / n_onc, 0), sem_onc = as.integer(n_onc == 0))]
    arrow::write_parquet(ii[, .(cns, n_onc, pac_por_onc, sem_onc)], arq("servico_onc"))
    print(summary(ii$n_onc)); print(mean(ii$sem_onc))
  }
}
message("15 concluído (blocos em ", dpo, ")")
