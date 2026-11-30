# site/R/auditoria.R — auditoria de proteção de dados ANTES de publicar (D47).
# Uso: Rscript site/R/auditoria.R <pasta do repositório público>
# Confere em TODOS os arquivos da pasta:
#   1. nenhum n < 10 visível nas tabelas de dados (colunas de contagem de pessoas);
#   2. nenhuma coluna de identificação individual (CNS, datas individuais, nome) e nenhum arquivo de microdados;
#   3. nenhum caminho local, token ou credencial;
#   4. ausência dos slides e da tese.
suppressPackageStartupMessages(library(data.table))
raiz <- commandArgs(TRUE)[1]; if (is.na(raiz)) raiz <- "."
stopifnot(dir.exists(raiz))
arqs <- list.files(raiz, recursive = TRUE, all.files = TRUE, full.names = TRUE)
arqs <- arqs[!grepl("(^|/)\\.git/", arqs)]
rel <- sub(paste0("^", normalizePath(raiz, winslash = "/"), "/?"), "", normalizePath(arqs, winslash = "/"))
falhas <- list(); ok <- function(teste, achados) { falhas[[teste]] <<- achados; cat(sprintf("%-62s %s\n", teste, if (length(achados)) paste("FALHOU:", length(achados)) else "OK")) }

# 1. contagens de pessoas < 10 em CSVs
col_contagem <- c("n", "n_total", "n_treino", "pacientes", "obitos", "n_pacientes", "em_risco", "n_mais_60d", "k")
csvs <- arqs[grepl("\\.csv$", arqs, ignore.case = TRUE)]
ach1 <- character()
for (f in csvs) { x <- tryCatch(fread(f, colClasses = "character", showProgress = FALSE), error = function(e) NULL); if (is.null(x)) next
  for (c in intersect(names(x), col_contagem)) { v <- suppressWarnings(as.numeric(x[[c]])); m <- which(!is.na(v) & v < 10 & v >= 0)
    if (length(m)) ach1 <- c(ach1, sprintf("%s: coluna %s, %d valor(es) < 10", basename(f), c, length(m))) } }
ok("1. Nenhuma contagem de pessoas < 10 nos CSVs", ach1)

# 1b. proporções publicadas devem vir de células com n >= 10 (n ausente => pct ausente)
ach1b <- character()
for (f in csvs) { x <- tryCatch(fread(f, colClasses = "character", showProgress = FALSE), error = function(e) NULL); if (is.null(x)) next
  if (all(c("n", "pct") %in% names(x))) { m <- which((x$n == "" | is.na(x$n)) & x$pct != "" & !is.na(x$pct)); if (length(m)) ach1b <- c(ach1b, sprintf("%s: %d pct sem n", basename(f), length(m))) } }
ok("1b. Nenhuma proporção publicada de célula suprimida", ach1b)

# 2. identificação individual
proib_col <- c("cns", "cpf", "nome", "nome_paciente", "dt_diag", "dt_trat", "data_nascimento", "dt_nasc", "aq_dtiden", "aq_dtintr", "ap_cnspcn")
ach2 <- character()
for (f in csvs) { h <- tolower(names(fread(f, nrows = 0, showProgress = FALSE))); b <- intersect(h, proib_col); if (length(b)) ach2 <- c(ach2, sprintf("%s: %s", basename(f), paste(b, collapse = ","))) }
micro <- rel[grepl("\\.(parquet|dbc|dbf|rds|rdata|feather|sqlite|duckdb)$", rel, ignore.case = TRUE)]
ok("2. Nenhuma coluna de identificação individual", ach2)
ok("2b. Nenhum arquivo de microdados (parquet, dbc, dbf, rds...)", micro)

# 3. caminhos locais, tokens e credenciais em qualquer arquivo de texto
txt <- arqs[grepl("\\.(r|qmd|md|csv|yml|yaml|json|geojson|js|css|scss|html|txt|lock|ps1|sh|cfg|gitignore)$|(^|/)(LICENSE|README)", arqs, ignore.case = TRUE)]
padroes <- c(caminho_windows = "[A-Za-z]:[/\\\\]+Users[/\\\\]", caminho_home = "/home/[a-z]+/|/Users/[A-Za-z]+/", onedrive = "OneDrive[/\\\\]",
  token_github = "gh[pousr]_[A-Za-z0-9]{20,}", chave_privada = "BEGIN (RSA |OPENSSH )?PRIVATE KEY", senha = "(?i)(password|senha|passwd)\\s*[:=]\\s*\\S+",
  aws = "AKIA[0-9A-Z]{16}", email_pessoal = "[A-Za-z0-9._%+-]+@(gmail|hotmail|yahoo|outlook)\\.com")
ach3 <- character()
txt <- txt[basename(txt) != "auditoria.R"]   # o próprio script contém os padrões procurados
for (f in txt) { l <- tryCatch(readLines(f, warn = FALSE, encoding = "UTF-8"), error = function(e) character())
  for (p in names(padroes)) { m <- grep(padroes[[p]], l, perl = TRUE); if (length(m)) ach3 <- c(ach3, sprintf("%s (linha %s): %s", sub(paste0("^", normalizePath(raiz, winslash = "/"), "/?"), "", normalizePath(f, winslash = "/")), paste(head(m, 3), collapse = ","), p)) } }
ok("3. Nenhum caminho local, token, senha ou e-mail pessoal", ach3)

# 4. slides e tese fora
ach4 <- rel[grepl("(^|/)(tese|apresentacao)(/|$)|\\.(pptx|docx)$|apresentacao\\.(qmd|html|pdf)$", rel, ignore.case = TRUE)]
ok("4. Sem slides e sem tese", ach4)

# 5. tamanho dos arquivos
grandes <- rel[file.size(arqs) > 50e6]
ok("5. Nenhum arquivo > 50 MB", grandes)

cat(sprintf("\nArquivos verificados: %d (CSVs: %d)\n", length(arqs), length(csvs)))
falhou <- Filter(length, falhas)
if (length(falhou)) { cat("\nDETALHES DAS FALHAS:\n"); for (k in names(falhou)) { cat("-", k, "\n"); cat(paste0("    ", head(falhou[[k]], 20), collapse = "\n"), "\n") }; quit(status = 1) }
cat("AUDITORIA APROVADA: nada impede a publicação.\n")
