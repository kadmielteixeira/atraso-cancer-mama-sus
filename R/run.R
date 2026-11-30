# run.R - ponto de entrada do pipeline (rodar da raiz do projeto).
#
#   Rscript R/run.R --ufs AC SE --inicio 2018 --fim 2022 --saida piloto
#   Rscript R/run.R --saida datasus_mama                 # Brasil inteiro, 2008 até hoje
#
# Opções: --etapa download|analise|tudo (padrão tudo) · --workers 4 · --sem-sim · --inicio-sim 1996
#         --washout 12 · --janela-final 12 · --limite-dias 730 · --motor duckdb|datatable
source("R/funcoes.R"); source("R/01_download.R"); source("R/02_coorte.R"); source("R/03_analises.R")

args <- commandArgs(TRUE)
opc <- function(nome, padrao, n = 1) {
  i <- match(nome, args); if (is.na(i)) return(padrao)
  if (n == 0) return(TRUE)
  fim <- i + 1; while (fim <= length(args) && !startsWith(args[fim], "--")) fim <- fim + 1
  v <- args[(i + 1):(fim - 1)]; if (n == 1) v[1] else v
}
saida <- opc("--saida", "datasus_mama")
etapa <- opc("--etapa", "tudo")
ufs <- toupper(opc("--ufs", UFS, n = Inf))
ini <- max(as.integer(opc("--inicio", 2008)), 2008L)
fim <- as.integer(opc("--fim", as.integer(format(Sys.Date(), "%Y"))))
dir.create(saida, showWarnings = FALSE, recursive = TRUE)
message(sprintf("Saída: %s | UFs: %s | AQ %d-%d | etapa: %s", saida, paste(ufs, collapse = " "), ini, fim, etapa))
t0 <- Sys.time()
if (etapa %in% c("download", "tudo"))
  etapa_download(saida, ufs, ini, fim, workers = as.integer(opc("--workers", 4)),
                 com_sim = !isTRUE(opc("--sem-sim", FALSE, n = 0)), ano_ini_sim = as.integer(opc("--inicio-sim", 1996)))
if (etapa %in% c("analise", "tudo"))
  etapa_analise(saida, washout_meses = as.integer(opc("--washout", 12)),
                janela_final_meses = as.integer(opc("--janela-final", 12)), limite_dias = as.integer(opc("--limite-dias", 730)),
                motor = opc("--motor", "duckdb"))
pico <- tryCatch(ps::ps_memory_info()[["peak_wset"]] / 2^20, error = function(e) NA_real_)
message(sprintf("Tempo total: %.1f min | memória do processo principal: atual %.0f MB, pico %.0f MB",
                as.numeric(difftime(Sys.time(), t0, units = "mins")), mem_mb(), pico))
