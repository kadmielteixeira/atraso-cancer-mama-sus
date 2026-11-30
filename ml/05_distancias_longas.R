# 05_distancias_longas.R - investigação das pacientes com distância residência-estabelecimento > 300 km (D33).
# Uso (da raiz): Rscript ml/05_distancias_longas.R <saida>
source("R/funcoes.R")
saida <- commandArgs(TRUE)[1]
b <- as.data.table(arrow::read_parquet(file.path(saida, "ml", "base_modelagem.parquet")))
pac <- as.data.table(arrow::read_parquet(file.path(saida, "coorte_pacientes.parquet"),
                                         col_select = c("cns", "mun_res", "mun_est", "pop_principal")))[pop_principal == 1]
ct <- as.data.table(arrow::read_parquet(file.path(saida, "ml", "centroides_municipios_2022.parquet")))
norm6 <- function(x) { x <- substr(x, 1, 6); fifelse(startsWith(x, "53"), "530010", x) }
b[pac, `:=`(r6 = norm6(i.mun_res), e6 = norm6(i.mun_est)), on = "cns"]
b[ct, `:=`(mun_res_nome = i.nome, uf_r = i.uf), on = .(r6 = cod6)]
b[ct, `:=`(mun_est_nome = i.nome, uf_e = i.uf), on = .(e6 = cod6)]
b[, longe := !is.na(dist_km) & dist_km > 300]
dir.create("ml/saidas", showWarnings = FALSE)

cat(sprintf("== Distância > 300 km: %s de %s pacientes (%s) | p99 = %.0f km | máx = %.0f km\n", br(sum(b$longe)), br(nrow(b)),
            pct(mean(b$longe), 2), quantile(b$dist_km, .99, na.rm = TRUE), max(b$dist_km, na.rm = TRUE)))

cat("\n== (a) Por UF de residência\n")
a <- b[, .(n = .N, n_longe = sum(longe), pct_longe = round(100 * mean(longe), 2)), keyby = uf_res][order(-pct_longe)]
print(a, row.names = FALSE); fwrite(a, "ml/saidas/dist300_por_uf.csv")

cat("\n== (b) 20 pares mais frequentes (residência -> estabelecimento), > 300 km\n")
p <- b[longe == TRUE, .(n = .N, dist_km_mediana = round(median(dist_km))), by = .(uf_res, mun_res_nome, mun_est_nome, uf_e)][order(-n)]
p[, pct_dos_longe := round(100 * n / sum(b$longe), 1)]
print(head(p, 20), row.names = FALSE); fwrite(p, "ml/saidas/dist300_pares.csv")
destino <- b[longe == TRUE, .(n = .N), by = .(mun_est_nome, uf_e)][order(-n)][, pct := round(100 * n / sum(n), 1)]
cat("\nMunicípios de destino mais frequentes (> 300 km):\n"); print(head(destino, 15), row.names = FALSE)
CAPITAIS <- c("Porto Velho", "Rio Branco", "Manaus", "Boa Vista", "Belém", "Macapá", "Palmas", "São Luís", "Teresina", "Fortaleza",
              "Natal", "João Pessoa", "Recife", "Maceió", "Aracaju", "Salvador", "Belo Horizonte", "Vitória", "Rio de Janeiro",
              "São Paulo", "Curitiba", "Florianópolis", "Porto Alegre", "Campo Grande", "Cuiabá", "Goiânia", "Brasília")
cat(sprintf("Destino = capital: %s | Barretos (Hospital de Amor): %s | destino em outra UF: %s\n",
            pct(b[longe == TRUE, mean(mun_est_nome %in% CAPITAIS)]), pct(b[longe == TRUE, mean(mun_est_nome == "Barretos")]),
            pct(b[longe == TRUE, mean(uf_r != uf_e, na.rm = TRUE)])))

cat("\n== (c) Município de residência diferente entre as APACs da paciente\n")
con <- DBI::dbConnect(duckdb::duckdb()); on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
DBI::dbExecute(con, "SET memory_limit = '3GB'; SET threads = 4;")
DBI::dbWriteTable(con, "alvo", b[, .(cns)])
m <- setDT(DBI::dbGetQuery(con, sprintf("
  SELECT a.AP_CNSPCN AS cns, count(DISTINCT CASE WHEN substr(a.AP_MUNPCN, 1, 2) = '53' THEN '530010' ELSE substr(a.AP_MUNPCN, 1, 6) END) AS n_mun
  FROM read_parquet('%s/*.parquet', union_by_name = true) a JOIN alvo t ON a.AP_CNSPCN = t.cns
  WHERE a.AP_SEXO = 'F' GROUP BY 1", normalizePath(file.path(saida, "brutos_filtrados", "AQ"), winslash = "/"))))
b[m, n_mun_res := as.integer(i.n_mun), on = "cns"]
mc <- b[, .(n = .N, pct_muda_municipio = round(100 * mean(n_mun_res > 1, na.rm = TRUE), 1)), keyby = .(grupo = fifelse(longe, "> 300 km", "<= 300 km"))]
print(mc, row.names = FALSE)

cat("\n== (d) Perfil: > 300 km vs. <= 300 km\n")
prof <- function(d) d[, .(n = .N, pct_mais_60d = round(100 * mean(mais_60d), 1), mediana_dias = as.numeric(median(atraso_dias)),
                         idade_mediana = as.numeric(median(idade_anos, na.rm = TRUE)), pct_paliativa_IV = round(100 * mean(finalidade == "Paliativa IV"), 1),
                         pct_hormonio = round(100 * mean(tipo == "Hormonioterapia"), 1), pct_estadio_IV = round(100 * mean(estadio == "IV"), 1),
                         pct_CACON = round(100 * mean(habilitacao_onc == "CACON"), 1), pct_publica = round(100 * mean(natureza_juridica == "Pública"), 1),
                         pct_norte = round(100 * mean(regiao_res == "Norte"), 1))]
pf <- rbind(cbind(grupo = "> 300 km", prof(b[longe == TRUE])), cbind(grupo = "<= 300 km", prof(b[longe == FALSE])))
print(pf, row.names = FALSE); fwrite(pf, "ml/saidas/dist300_perfil.csv")
cat("Por região de residência (% > 60 dias):\n")
print(dcast(b[, .(pct = round(100 * mean(mais_60d), 1)), by = .(regiao_res, grupo = fifelse(longe, "> 300 km", "<= 300 km"))], regiao_res ~ grupo, value.var = "pct"), row.names = FALSE)
cat("Por ano (n > 300 km e %):\n"); print(b[, .(n_longe = sum(longe), pct_longe = round(100 * mean(longe), 2)), keyby = ano_diag], row.names = FALSE)
