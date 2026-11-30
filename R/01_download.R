# 01_download.R - baixa AQ (SIA/SUS) e SIM, filtra C50 na hora e salva parquet por arquivo.
# Retomável: arquivos já processados são pulados; cada arquivo é gravado em .tmp e renomeado.
# Todas as colunas dos registros C50 são mantidas (texto), para reprodutibilidade.
# Log por arquivo em <saida>/logs/download_log.csv (registros totais, C50, segundos, bytes, memória).

processar_arquivo <- function(tarefa) {
  source("R/funcoes.R", local = TRUE)
  with(tarefa, {
    if (file.exists(saida_parquet))
      return(data.table(arquivo = nome, tipo = tipo, status = "ja_existia"))
    tmp <- tempfile(fileext = ".dbc"); on.exit(unlink(tmp), add = TRUE)
    t0 <- Sys.time()
    r <- tryCatch({
      ftp_baixar(dir, nome, tmp); t_dl <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
      bytes <- file.size(tmp)
      d <- ler_dbc(tmp, filtro_bruto = if (tipo == "AQ") pre_aq else pre_sim)
      n_total <- attr(d, "n_total"); n_col <- ncol(d); setattr(d, "n_total", NULL)
      d <- if (tipo == "AQ") filtro_aq(d) else filtro_sim(d)
      d[, ARQUIVO := nome]
      arrow::write_parquet(d, paste0(saida_parquet, ".tmp"))
      file.rename(paste0(saida_parquet, ".tmp"), saida_parquet)
      data.table(arquivo = nome, tipo = tipo, status = "ok", n_total = n_total, n_filtrado = nrow(d),
                 n_colunas = n_col, bytes_dbc = bytes, seg_download = round(t_dl, 2),
                 seg_total = round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 2),
                 mem_mb = round(mem_mb(), 1))
    }, error = function(e) data.table(arquivo = nome, tipo = tipo, status = paste("ERRO:", conditionMessage(e))))
    r
  })
}

etapa_download <- function(saida, ufs, ano_ini, ano_fim, workers = 4, com_sim = TRUE, ano_ini_sim = 1996) {
  dir_aq <- file.path(saida, "brutos_filtrados", "AQ"); dir_sim <- file.path(saida, "brutos_filtrados", "SIM")
  dir.create(dir_aq, recursive = TRUE, showWarnings = FALSE); dir.create(dir_sim, recursive = TRUE, showWarnings = FALSE)
  dir.create(file.path(saida, "logs"), showWarnings = FALSE)

  message("Listando arquivos AQ no FTP do DATASUS...")
  nomes <- ftp_listar(DIR_AQ)
  m <- regmatches(nomes, regexec("^AQ([A-Z]{2})(\\d{2})(\\d{2})\\.DBC$", nomes, ignore.case = TRUE))
  aq <- rbindlist(lapply(m[lengths(m) == 4], function(x)
    data.table(nome = x[1], uf = toupper(x[2]), ano = 2000L + as.integer(x[3]), mes = as.integer(x[4]))))
  aq <- aq[uf %in% ufs & between(ano, ano_ini, ano_fim)]
  tarefas <- lapply(seq_len(nrow(aq)), function(i) list(
    dir = DIR_AQ, nome = aq$nome[i], tipo = "AQ",
    saida_parquet = normalizePath(file.path(dir_aq, sub("\\.dbc$", ".parquet", aq$nome[i], ignore.case = TRUE)), mustWork = FALSE)))
  message(sprintf("  %d arquivos AQ no recorte.", length(tarefas)))

  if (com_sim) {
    message("Listando arquivos do SIM...")
    vistos <- character(); n0 <- length(tarefas)
    for (d in DIRS_SIM) {                         # finais primeiro; preliminares só se faltar
      nomes <- tryCatch(ftp_listar(d), error = function(e) { message("  [aviso] ", conditionMessage(e)); character() })
      m <- regmatches(nomes, regexec("^DO([A-Z]{2})(\\d{4})\\.DBC$", nomes, ignore.case = TRUE))
      for (x in m[lengths(m) == 3]) {
        chave <- paste(toupper(x[2]), x[3])
        if (!(toupper(x[2]) %in% ufs) || as.integer(x[3]) < ano_ini_sim || chave %in% vistos) next
        vistos <- c(vistos, chave)
        tarefas[[length(tarefas) + 1]] <- list(dir = d, nome = x[1], tipo = "SIM",
          saida_parquet = normalizePath(file.path(dir_sim, sub("\\.dbc$", ".parquet", x[1], ignore.case = TRUE)), mustWork = FALSE))
      }
    }
    message(sprintf("  %d arquivos do SIM.", length(tarefas) - n0))
  }

  pend <- Filter(function(t) !file.exists(t$saida_parquet), tarefas)
  message(sprintf("\n%d arquivos pendentes (de %d). Processando com %d processos...", length(pend), length(tarefas), workers))
  t0 <- Sys.time()
  if (length(pend)) {
    if (workers > 1) {
      cl <- parallel::makePSOCKcluster(workers); on.exit(parallel::stopCluster(cl), add = TRUE)
      parallel::clusterCall(cl, setwd, getwd())
    }
    arq_log <- file.path(saida, "logs", "download_log.csv")
    lotes <- split(pend, ceiling(seq_along(pend) / (10 * workers)))   # log e progresso a cada lote
    feitos <- 0; n_ok <- 0; erros <- list()
    for (lote in lotes) {
      res <- if (workers > 1) parallel::parLapplyLB(cl, lote, processar_arquivo) else lapply(lote, processar_arquivo)
      log <- rbindlist(res, fill = TRUE)
      log[, gravado_em := format(Sys.time(), "%Y-%m-%d %H:%M:%S")]
      fwrite(log, arq_log, append = file.exists(arq_log))
      feitos <- feitos + length(lote); n_ok <- n_ok + log[status == "ok", .N]
      erros[[length(erros) + 1]] <- log[startsWith(status, "ERRO")]
      min_ <- as.numeric(difftime(Sys.time(), t0, units = "mins"))
      message(sprintf("  [%s] %d/%d arquivos (%.0f%%) | %.0f min decorridos, ~%.0f min restantes | último: %s",
                      format(Sys.time(), "%H:%M"), feitos, length(pend), 100 * feitos / length(pend), min_,
                      min_ / feitos * (length(pend) - feitos), log$arquivo[nrow(log)]))
    }
    erros <- rbindlist(erros, fill = TRUE)
    message(sprintf("Concluído em %.1f min. OK: %d | erros: %d", as.numeric(difftime(Sys.time(), t0, units = "mins")),
                    n_ok, nrow(erros)))
    if (nrow(erros)) { message("Rode de novo para tentar só os que falharam:"); print(head(erros[, .(arquivo, status)], 20)) }
  }
  invisible(NULL)
}
