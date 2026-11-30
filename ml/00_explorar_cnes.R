# 00_explorar_cnes.R - lista o CNES no FTP do DATASUS (ST = estabelecimentos, HB = habilitações).
# Uso (da raiz): Rscript ml/00_explorar_cnes.R
source("R/funcoes.R")
b <- "/dissemin/publicos/CNES/200508_"
print(ftp_listar(b))
print(head(ftp_listar(paste0(b, "/Auxiliar")), 20))
print(tryCatch(head(ftp_listar(paste0(b, "/Doc")), 20), error = function(e) "sem /Doc"))
for (s in c("ST", "HB")) {
  t <- ftp_listar_tamanhos(paste0(b, "/Dados/", s))
  t <- t[grepl("^[A-Z]{4}\\d{4}\\.dbc$", nome, ignore.case = TRUE)]
  t[, ym := substr(nome, 5, 8)]
  dez <- t[substr(ym, 3, 4) == "12"]
  cat(sprintf("%s: %d arquivos (%s a %s) | dezembros: %d arquivos, %.0f MB, maior %s (%.1f MB)\n", s, nrow(t),
              min(t$ym), max(t$ym), nrow(dez), sum(dez$bytes) / 2^20, dez[which.max(bytes), nome], max(dez$bytes) / 2^20))
}
