# 01_habilitacoes_oncologia.R - confere na tabela oficial (TAB_CNES/DBF/HABILITA.DBF) os códigos de
# habilitação em alta complexidade em oncologia (UNACON, CACON etc.) e grava a lista usada no projeto.
# Uso (da raiz): Rscript ml/01_habilitacoes_oncologia.R <pasta com TAB_CNES extraído>
suppressPackageStartupMessages(library(data.table))
s <- commandArgs(TRUE)[1]
f <- list.files(file.path(s, "DBF"), "^HABILITA\\.DBF$", ignore.case = TRUE, full.names = TRUE)
h <- setDT(foreign::read.dbf(f, as.is = TRUE))
for (j in names(h)) if (is.character(h[[j]])) set(h, j = j, value = trimws(iconv(h[[j]], "latin1", "UTF-8")))
cat("Colunas:", names(h), "| linhas:", nrow(h), "\n")
onc <- h[grepl("ONCOL|UNACON|CACON|QUIMIO|RADIOT|HEMATO", toupper(DS_HABIL))]
print(onc, nrows = 80)
dir.create("ml/saidas", showWarnings = FALSE, recursive = TRUE)
fwrite(h, "ml/saidas/cnes_habilita_tabela_oficial.csv")
fwrite(onc, "ml/saidas/cnes_habilitacoes_oncologia_candidatas.csv")
