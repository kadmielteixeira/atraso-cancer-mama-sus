# 02_baixar_cnes.R - baixa CNES ST (estabelecimentos) e HB (habilitações) de DEZEMBRO de cada ano
# (situação conhecida antes de qualquer diagnóstico do ano seguinte) e grava parquet por arquivo.
# Retomável. Uso (da raiz): Rscript ml/02_baixar_cnes.R <saida> [ano_ini] [ano_fim]
source("R/funcoes.R")
a <- commandArgs(TRUE); saida <- a[1]
ano_ini <- if (length(a) > 1) as.integer(a[2]) else 2008L
ano_fim <- if (length(a) > 2) as.integer(a[3]) else 2024L
base <- "/dissemin/publicos/CNES/200508_/Dados"
COLS <- list(ST = c("CNES", "CODUFMUN", "COMPETEN", "NAT_JUR", "NATUREZA", "ESFERA_A", "TPGESTAO", "TP_UNID", "VINC_SUS", "PF_PJ", "NIV_DEP"),
             HB = c("CNES", "CODUFMUN", "COMPETEN", "SGRUPHAB", "CMPT_INI", "CMPT_FIM"))
for (tp in c("ST", "HB")) {
  dir_out <- file.path(saida, "cnes", tp); dir.create(dir_out, recursive = TRUE, showWarnings = FALSE)
  nomes <- grep(sprintf("^%s[A-Z]{2}\\d{2}12\\.dbc$", tp), ftp_listar(file.path(base, tp)), value = TRUE, ignore.case = TRUE)
  nomes <- nomes[between(2000L + as.integer(substr(nomes, 5, 6)), ano_ini, ano_fim)]
  cat(tp, ":", length(nomes), "arquivos\n")
  for (n in nomes) {
    out <- file.path(dir_out, sub("\\.dbc$", ".parquet", n, ignore.case = TRUE))
    if (file.exists(out)) next
    tmp <- tempfile(fileext = ".dbc")
    ok <- tryCatch({
      ftp_baixar(file.path(base, tp), n, tmp)
      d <- ler_dbc(tmp)
      faltam <- setdiff(COLS[[tp]], names(d))
      for (f in faltam) set(d, j = f, value = NA_character_)
      d <- d[, COLS[[tp]], with = FALSE][, ARQUIVO := n]
      arrow::write_parquet(d, out); TRUE
    }, error = function(e) { message("ERRO ", n, ": ", conditionMessage(e)); FALSE })
    unlink(tmp)
  }
}
# colunas presentes em um arquivo antigo e um recente (para documentação)
for (tp in c("ST", "HB")) {
  f <- sort(list.files(file.path(saida, "cnes", tp), full.names = TRUE))
  for (x in f[c(1, length(f))]) { d <- arrow::read_parquet(x)
    cat(tp, basename(x), "| linhas:", nrow(d), "| % NAT_JUR preenchido:", if ("NAT_JUR" %in% names(d)) round(100 * mean(!is.na(d$NAT_JUR)), 1) else "-", "\n") }
}
