# funcoes.R - configuração e funções comuns do pipeline.
suppressPackageStartupMessages(library(data.table))

FTP_HOST <- "ftp://ftp.datasus.gov.br"
DIR_AQ   <- "/dissemin/publicos/SIASUS/200801_/Dados"
DIRS_SIM <- c("/dissemin/publicos/SIM/CID10/DORES",    # finais
              "/dissemin/publicos/SIM/PRELIM/DORES")   # preliminares (só se faltar o final)
UFS <- c("AC", "AL", "AM", "AP", "BA", "CE", "DF", "ES", "GO", "MA", "MG", "MS", "MT", "PA",
         "PB", "PE", "PI", "PR", "RJ", "RN", "RO", "RR", "RS", "SC", "SE", "SP", "TO")

# nome lógico -> coluna (Informe Técnico SIASUS 2019/07)
COLS_AQ <- c(cns = "AP_CNSPCN", cmp = "AP_CMP", cmp_proc = "AP_MVM", cid = "AP_CIDPRI",
             cid_topo = "AQ_CID10", sexo = "AP_SEXO", cod_idade = "AP_COIDADE", idade = "AP_NUIDADE",
             raca = "AP_RACACOR", mun_res = "AP_MUNPCN", mun_est = "AP_UFMUN", cnes = "AP_CODUNI",
             proc = "AP_PRIPAL", autoriz = "AP_AUTORIZ", tp_apac = "AP_TPAPAC",
             dt_diag = "AQ_DTIDEN", dt_trat = "AQ_DTINTR", estadio = "AQ_ESTADI",
             trat_ant = "AQ_TRANTE", dt_trat_ant1 = "AQ_DTINI1", cid_trat_ant1 = "AQ_CIDINI1",
             cont_trat = "AQ_CONTTR", motsai = "AP_MOTSAI", obito = "AP_OBITO")
COLS_SIM <- c(causa = "CAUSABAS", sexo = "SEXO", dt_obito = "DTOBITO", idade = "IDADE",
              mun_res = "CODMUNRES")

INICIO_COVID <- as.IDate("2020-03-01")
LIMIAR_DIAS  <- 60L
DIAS_MES     <- 30.4375
DATA_MIN_PLAUSIVEL <- as.IDate("2000-01-01")

# Paleta (validada para daltonismo) e tintas de texto - mesma do script original
AZUL <- "#257de0"; LARANJA <- "#f47230"; AQUA <- "#00b894"; AMARELO <- "#f2a600"; MAGENTA <- "#ee7fac"
CINZA_REF <- "#666666"; TXT1 <- "#191919"; TXT2 <- "#666666"; GRADE <- "#e6e6e6"

br <- function(n) format(round(n), big.mark = ".", decimal.mark = ",", scientific = FALSE, trim = TRUE)
pct <- function(x, d = 1) paste0(formatC(100 * x, format = "f", digits = d, decimal.mark = ","), "%")
mem_mb <- function() tryCatch(ps::ps_memory_info()[["rss"]] / 2^20, error = function(e) NA_real_)

# ---------------------------------------------------------------- FTP
ftp_listar <- function(dir, detalhes = FALSE, tentativas = 4) {
  for (i in seq_len(tentativas)) {
    r <- tryCatch({
      h <- curl::new_handle(dirlistonly = !detalhes, connecttimeout = 60)
      x <- curl::curl_fetch_memory(paste0(FTP_HOST, dir, "/"), handle = h)
      l <- strsplit(rawToChar(x$content), "\r?\n")[[1]]; l[nzchar(l)]
    }, error = function(e) { message("  [aviso] listagem de ", dir, " falhou: ", conditionMessage(e)); NULL })
    if (!is.null(r)) return(r)
    Sys.sleep(5 * i)
  }
  stop("Não consegui listar ", dir)
}

# Listagem com tamanho (formato DOS do Microsoft FTP Service: "MM-DD-YY HH:MMxM tamanho nome")
ftp_listar_tamanhos <- function(dir) {
  l <- ftp_listar(dir, detalhes = TRUE)
  p <- regmatches(l, regexec("^\\S+\\s+\\S+\\s+(\\d+)\\s+(\\S+)$", l))
  p <- p[lengths(p) == 3]
  data.table(nome = vapply(p, `[`, "", 3), bytes = as.numeric(vapply(p, `[`, "", 2)))
}

ftp_baixar <- function(dir, nome, destino, tentativas = 4) {
  for (i in seq_len(tentativas)) {
    # sem isto uma transferência parada pode travar o worker por horas (visto no nacional: 8.673 s)
    h <- curl::new_handle(connecttimeout = 60, low_speed_limit = 1000, low_speed_time = 60)
    ok <- tryCatch({ curl::curl_download(paste0(FTP_HOST, dir, "/", nome), destino, quiet = TRUE, handle = h); TRUE },
                   error = function(e) if (i == tentativas) stop(e) else FALSE)
    if (ok) return(invisible(destino))
    Sys.sleep(5 * i)
  }
}

# ---------------------------------------------------------------- leitura
# Lê .dbc (read.dbc), confere nº de linhas com o cabeçalho DBF, converte latin1 -> UTF-8,
# tira espaços e padroniza vazio = NA (DECISOES D06).
# filtro_bruto (opcional): função(data.table) -> lógico, aplicada ANTES da conversão de texto,
# para economizar memória em arquivos grandes; o nº total de linhas fica em attr(, "n_total").
ler_dbc <- function(caminho, filtro_bruto = NULL) {
  con <- file(caminho, "rb"); cab <- readBin(con, "raw", 12); close(con)
  n_cab <- readBin(cab[5:8], "integer", size = 4, endian = "little")
  df <- read.dbc::read.dbc(caminho, as.is = TRUE)
  setDT(df)
  if (nrow(df) != n_cab) stop(sprintf("%s: %d linhas lidas, cabeçalho DBF diz %d", basename(caminho), nrow(df), n_cab))
  if (!is.null(filtro_bruto)) df <- df[filtro_bruto(df)]
  for (c in names(df)) {
    x <- df[[c]]
    if (!is.character(x)) x <- as.character(x)
    x <- trimws(iconv(x, from = "latin1", to = "UTF-8")); x[x == ""] <- NA
    set(df, j = c, value = x)
  }
  setattr(df, "n_total", n_cab)
  df
}

comeca <- function(x, p) startsWith(x, p) %in% TRUE   # startsWith que trata NA como FALSE
filtro_aq  <- function(d) d[comeca(AP_CIDPRI, "C50") | comeca(AQ_CID10, "C50")]
filtro_sim <- function(d) d[comeca(CAUSABAS, "C50") & SEXO %in% c("2", "F")]
# versões "brutas" (texto ainda sem trim/conversão): selecionam um superconjunto seguro,
# e o filtro definitivo acima é reaplicado depois da conversão
pre_aq  <- function(d) grepl("C50", d$AP_CIDPRI, fixed = TRUE, useBytes = TRUE) | grepl("C50", d$AQ_CID10, fixed = TRUE, useBytes = TRUE)
pre_sim <- function(d) grepl("C50", d$CAUSABAS, fixed = TRUE, useBytes = TRUE)

ler_pasta <- function(pasta, colunas = NULL) {
  arqs <- sort(list.files(pasta, "\\.parquet$", full.names = TRUE))
  if (!length(arqs)) return(data.table())
  le <- function(a) as.data.table(if (is.null(colunas)) arrow::read_parquet(a)
                                  else arrow::read_parquet(a, col_select = tidyselect::any_of(colunas)))
  rbindlist(lapply(arqs, le), fill = TRUE)
}

# Arquivos auxiliares do TAB_SIA oficial (FTP DATASUS), extraídos uma vez para <saida>/auxiliar
tab_sia_arquivo <- function(saida, nome) {
  arq <- file.path(saida, "auxiliar", nome)
  if (!file.exists(arq)) {
    dir.create(dirname(arq), recursive = TRUE, showWarnings = FALSE)
    zip <- tempfile(fileext = ".zip"); on.exit(unlink(zip), add = TRUE)
    ftp_baixar("/dissemin/publicos/SIASUS/200801_/Auxiliar", "TAB_SIA.zip", zip)
    dentro <- grep(paste0("(^|/)", nome, "$"), unzip(zip, list = TRUE)$Name, value = TRUE, ignore.case = TRUE)[1]
    unzip(zip, files = dentro, exdir = tempdir(), junkpaths = TRUE)
    file.copy(file.path(tempdir(), basename(dentro)), arq)
  }
  arq
}

# Tabela SIGTAP: código -> descrição (TB_SIGTAW.dbf)
sigtap <- function(saida) {
  s <- setDT(foreign::read.dbf(tab_sia_arquivo(saida, "TB_SIGTAW.dbf"), as.is = TRUE))
  s[, .(proc = trimws(IP_COD), proc_desc = trimws(iconv(IP_DSCR, "latin1", "UTF-8")))]
}

# Formas de organização do SIGTAP: 6 primeiros dígitos -> nome (CNV/FORMORGS.CNV)
sigtap_formas <- function(saida) {
  l <- iconv(readLines(tab_sia_arquivo(saida, "FORMORGS.CNV"), warn = FALSE), "latin1", "UTF-8")
  # linhas: "  110  030404<TAB>Nome (às vezes truncado e colado no código)<TAB?>   030404"
  m <- regmatches(l, regexec("^\\s*\\d+\\s+(\\d{6})\\t(.*)$", l))
  m <- m[lengths(m) == 3]
  nome <- trimws(sub("[\\s\\t]*\\d{6}[\\s\\t]*$", "", vapply(m, `[`, "", 3), perl = TRUE))
  unique(data.table(forma = vapply(m, `[`, "", 2), forma_nome = nome), by = "forma")
}

# Finalidade pela forma de organização do SIGTAP (TAB_SIA/CNV/FORMORGS.CNV; D15)
finalidade_proc <- function(proc) fcase(startsWith(proc, "030404"), "Prévia (neoadjuvante/citorredutora)",
                                        startsWith(proc, "030405"), "Adjuvante (profilática)",
                                        startsWith(proc, "030402"), "Paliativa",
                                        default = "Outra")

# Tipo de terapia pela descrição SIGTAP (D16): hormonioterapia vs. quimioterapia/outras sistêmicas
REGEX_HORMONIO <- "HORMONIOTERAPIA|POR HORMON"
tipo_proc_desc <- function(desc) fifelse(grepl(REGEX_HORMONIO, desc), "Hormonioterapia", "Quimioterapia")

ymd <- function(x) as.IDate(x, format = "%Y%m%d")
