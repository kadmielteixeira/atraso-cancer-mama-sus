# 14c - mesmo que 14_baixar_cnes_pf.R, em ordem aleatória (processos extras em paralelo; semente = 2º argumento).
# 14_baixar_cnes_pf.R - Parte 3 (pós-hoc, D38): CNES-PF (profissionais) só de DEZEMBRO, 2008-2024.
# Confirma o CBO na tabela oficial do CNES (TAB_CNES.zip -> CBO), filtra os CBOs de oncologia JÁ NA LEITURA
# (antes da conversão de texto) e guarda só as colunas necessárias. Retomável (pula arquivos já gravados).
# Uso (da raiz): Rscript ml/14_baixar_cnes_pf.R <saida>
source("R/funcoes.R")
saida <- commandArgs(TRUE)[1]
dir_pf <- file.path(saida, "cnes", "PF"); dir.create(dir_pf, recursive = TRUE, showWarnings = FALSE)
dir_aux <- file.path(saida, "auxiliar", "TAB_CNES"); dir.create(dir_aux, recursive = TRUE, showWarnings = FALSE)

# 1. tabela oficial de CBO do CNES
zipf <- file.path(saida, "auxiliar", "TAB_CNES.zip")
if (!file.exists(zipf)) ftp_baixar("/dissemin/publicos/CNES/200508_/Auxiliar", "TAB_CNES.zip", zipf)
utils::unzip(zipf, exdir = dir_aux)
# a tabela CBO 2002 do CNES está em DBF/CBO.dbf (os .cnv MEDICOS/CBO_94 usam a CBO de 1994)
cbo <- setDT(foreign::read.dbf(file.path(dir_aux, "DBF", "CBO.dbf"), as.is = TRUE))[, DS_CBO := iconv(DS_CBO, "latin1", "UTF-8")]
onc <- cbo[grepl("ONCOLOG|CANCEROL", DS_CBO, ignore.case = TRUE)]
cat("CBOs de oncologia na tabela oficial (TAB_CNES/DBF/CBO.dbf):\n"); print(onc)
fwrite(onc, file.path(saida, "auxiliar", "cbo_oncologia_tabela_oficial.csv"))
cods <- onc$CBO      # guarda todos os de oncologia na leitura; a contagem usa só os de oncologia CLÍNICA (D38)
stopifnot("225121" %in% cods)   # médico oncologista clínico (CBO 2002) - confirmado na tabela oficial

# 2. arquivos PF de dezembro
base <- "/dissemin/publicos/CNES/200508_/Dados/PF"
nomes <- grep("^PF[A-Z]{2}\\d{2}12\\.dbc$", ftp_listar(base), value = TRUE, ignore.case = TRUE)
nomes <- nomes[between(2000L + as.integer(substr(nomes, 5, 6)), 2008L, 2024L)]
set.seed(as.integer(commandArgs(TRUE)[2])); nomes <- sample(nomes); cat("PF dezembro 2008-2024 (ordem aleatória):", length(nomes), "arquivos\n")
COLS <- c("CNES", "CODUFMUN", "CBO", "CNS_PROF", "COMPETEN", "PROF_SUS", "HORAOUTR", "HORAHOSP", "HORA_AMB")
filtro <- function(df) { cb <- trimws(as.character(df$CBO)); cb %in% cods }
t0 <- Sys.time(); k <- 0
for (n in nomes) {
  k <- k + 1
  out <- file.path(dir_pf, sub("\\.dbc$", ".parquet", n, ignore.case = TRUE))
  if (file.exists(out)) next
  tmp <- tempfile(fileext = ".dbc")
  ok <- tryCatch({
    ftp_baixar(base, n, tmp)
    d <- ler_dbc(tmp, filtro_bruto = filtro)
    for (f in setdiff(COLS, names(d))) set(d, j = f, value = NA_character_)
    d <- d[, COLS, with = FALSE][, ARQUIVO := n]
    attr(d, "n_total") <- NULL
    arrow::write_parquet(d, out); TRUE
  }, error = function(e) { message("ERRO ", n, ": ", conditionMessage(e)); FALSE })
  unlink(tmp)
  el <- as.numeric(difftime(Sys.time(), t0, units = "mins"))
  cat(sprintf("[%d/%d] %s %s | %.1f min\n", k, length(nomes), n, if (ok) "ok" else "FALHA", el))
}
feitos <- length(list.files(dir_pf, pattern = "parquet$"))
cat(sprintf("PF concluído: %d de %d arquivos\n", feitos, length(nomes)))
