# 02_coorte.R - monta a coorte (1 linha por CNS) e o fluxo de seleção (STROBE/RECORD).
# Definições: DECISOES D08, D09, D15, D16, D20-D24. Motor da agregação: D13 (lotes por CNS: D19).
#
# A etapa pesada (registro -> paciente) tem dois motores com a MESMA lógica:
#   "duckdb"     (padrão) consulta os parquet em disco, em lotes de pacientes (hash do CNS);
#                necessário na escala nacional (31 mi registros)
#   "datatable"  carrega tudo na memória; mantido como referência para validar o duckdb
# Daí em diante (janela, exclusões, variáveis derivadas) o código é o mesmo para os dois.
#
# Rótulo de finalidade/tipo por APAC (D15/D16): 1ª letra = finalidade SIGTAP (P prévia 030404,
# A adjuvante 030405, L paliativa 030402, O outra/ausente); 2ª letra = tipo (h hormonioterapia, q demais).

ATRIB_PACIENTE <- c("cid", "cid_topo", "cod_idade", "idade", "raca", "mun_res", "mun_est", "cnes", "proc", "estadio", "uf_arquivo")
ROTULOS_REGISTRO <- c("APACs de quimioterapia com CID C50 (AP_CIDPRI ou AQ_CID10)", "Com CNS do paciente preenchido",
                      "Sexo feminino (AP_SEXO = F)", "Competência de atendimento (AP_CMP) válida")

codigos_hormonio <- function(saida) sigtap(saida)[grepl(REGEX_HORMONIO, proc_desc), sort(unique(proc))]

# ---------------------------------------------------------------- motor de referência (memória)
agregar_datatable <- function(saida, cod_hormonio) {
  aq <- ler_pasta(file.path(saida, "brutos_filtrados", "AQ"), colunas = c(COLS_AQ, "ARQUIVO"))
  if (!nrow(aq)) stop("Nenhum dado AQ encontrado. Rode a etapa de download primeiro.")
  faltam <- setdiff(COLS_AQ, names(aq))
  if (length(faltam)) stop("Colunas ausentes nos AQ: ", paste(faltam, collapse = ", "))
  aq <- aq[, c(COLS_AQ, "ARQUIVO"), with = FALSE]
  setnames(aq, COLS_AQ, names(COLS_AQ))
  aq[, uf_arquivo := substr(ARQUIVO, 3, 4)]
  qual <- list(); cont <- list()
  conta <- function(d) data.table(registros = nrow(d), pacientes = uniqueN(d$cns, na.rm = TRUE))

  cont[[1]] <- conta(aq)
  qual$cns_com_sexo_discordante <- aq[!is.na(cns) & sexo %in% c("F", "M"), uniqueN(sexo), by = cns][, mean(V1 > 1)]
  aq <- aq[!is.na(cns)];   cont[[2]] <- conta(aq)
  aq <- aq[sexo %in% "F"]; cont[[3]] <- conta(aq)
  aq[, cmp_dt := as.IDate(paste0(substr(cmp, 1, 6), "01"), format = "%Y%m%d")]
  aq <- aq[!is.na(cmp_dt)]; cont[[4]] <- conta(aq)
  aq[, fim_cmp := as.IDate(seq(as.Date(cmp_dt[1]), by = "month", length.out = 2)[2] - 1), by = cmp_dt]

  for (v in c("dt_diag", "dt_trat")) {
    bruto <- aq[[v]]; dt <- ymd(bruto)
    q <- c(vazia = sum(is.na(bruto)), invalida = sum(!is.na(bruto) & is.na(dt)),
           antes_2000 = sum(dt < DATA_MIN_PLAUSIVEL, na.rm = TRUE), depois_cmp = sum(dt > aq$fim_cmp, na.rm = TRUE))
    qual[[paste0("datas_", v)]] <- c(q, total = nrow(aq))
    dt[dt < DATA_MIN_PLAUSIVEL | dt > aq$fim_cmp] <- NA
    set(aq, j = v, value = dt)
  }
  aq[, dt_trat_ant1 := ymd(dt_trat_ant1)]

  aq[, trante_codificado := trat_ant %in% c("S", "N")]
  blocos <- aq[, .(prop_sn = mean(trante_codificado), n = .N), by = .(uf_arquivo, cmp_dt)]
  qual$trante_blocos <- blocos
  aq[blocos, bloco_sn_ok := i.prop_sn >= 0.95, on = .(uf_arquivo, cmp_dt)]
  aq[, q1o := NA_integer_]
  aq[bloco_sn_ok & (trat_ant == "S" | !is.na(dt_trat_ant1)), q1o := 0L]
  aq[bloco_sn_ok & trat_ant == "N" & is.na(dt_trat_ant1), q1o := 1L]

  aq[, lab := paste0(fcase(startsWith(proc, "030404"), "P", startsWith(proc, "030405"), "A",
                           startsWith(proc, "030402"), "L", default = "O"),
                     fifelse(proc %in% cod_hormonio, "h", "q"))]

  setorder(aq, cns, cmp_dt, dt_trat, na.last = TRUE)   # estável: empates seguem a ordem dos arquivos
  primeiro_nao_na <- function(x) { i <- which(!is.na(x))[1]; if (is.na(i)) x[NA_integer_] else x[i] }
  pac <- aq[, c(lapply(.SD, primeiro_nao_na),
                .(primeira_cmp = min(cmp_dt), ultima_cmp = max(cmp_dt),
                  dt_diag = suppressWarnings(min(dt_diag, na.rm = TRUE)),
                  dt_trat = suppressWarnings(min(dt_trat, na.rm = TRUE)),
                  dt_trat_apac_inicial = suppressWarnings(min(dt_trat[tp_apac %in% "1"], na.rm = TRUE)),
                  n_diag_distintos = uniqueN(dt_diag, na.rm = TRUE),
                  quimio_primeiro_trat = q1o[1],          # do 1º registro (ordem de competência)
                  trante_1o_registro = trat_ant[1],
                  n_apacs = .N,
                  n_finalidades_1a_cmp = uniqueN(substr(lab[cmp_dt == min(cmp_dt)], 1, 1)),
                  rotulos_1a_cmp = paste(sort(unique(lab[cmp_dt == min(cmp_dt)]), method = "radix"), collapse = "|"),
                  sequencia_finalidades = paste(lab[c(TRUE, lab[-1] != lab[-.N])], collapse = ">"),
                  n_trocas_finalidade = sum(lab[-1] != lab[-.N]))),
            by = cns, .SDcols = ATRIB_PACIENTE]
  for (v in c("dt_diag", "dt_trat", "dt_trat_apac_inicial")) set(pac, i = which(is.infinite(pac[[v]])), j = v, value = NA)

  mvm <- as.IDate(paste0(substr(aq$cmp_proc, 1, 6), "01"), format = "%Y%m%d")
  qual$cmp_atendimento_range <- range(aq$cmp_dt)
  list(pac = pac, contagens = rbindlist(cont), qual = qual,
       cmp_min = min(mvm, na.rm = TRUE), cmp_max = max(mvm, na.rm = TRUE))
}

# ---------------------------------------------------------------- motor principal (DuckDB, fora da memória)
# Banco em disco + agregação em `baldes` lotes de pacientes (hash do CNS): cada paciente cai sempre
# no mesmo lote, então o resultado é idêntico ao de um lote só, com fração da memória (D19).
agregar_duckdb <- function(saida, cod_hormonio, baldes = 16, memoria = "4GB", threads = 4, log = message) {
  dir_aq <- normalizePath(file.path(saida, "brutos_filtrados", "AQ"), winslash = "/", mustWork = TRUE)
  tmp <- normalizePath(file.path(saida, "duckdb_tmp"), winslash = "/", mustWork = FALSE)
  unlink(tmp, recursive = TRUE); dir.create(tmp, showWarnings = FALSE)
  con <- DBI::dbConnect(duckdb::duckdb(dbdir = file.path(tmp, "coorte.duckdb")))
  on.exit({ DBI::dbDisconnect(con, shutdown = TRUE); unlink(tmp, recursive = TRUE) }, add = TRUE)
  q <- function(sql) DBI::dbGetQuery(con, sql)
  x <- function(sql) invisible(DBI::dbExecute(con, sql))
  x(sprintf("SET memory_limit = '%s'; SET threads = %d; SET temp_directory = '%s'; SET preserve_insertion_order = false;",
            memoria, threads, tmp))
  x(sprintf("CREATE VIEW bruto AS SELECT * FROM read_parquet('%s/*.parquet', union_by_name = true, filename = true, file_row_number = true)", dir_aq))
  faltam <- setdiff(COLS_AQ, names(q("SELECT * FROM bruto LIMIT 0")))
  if (length(faltam)) stop("Colunas ausentes nos AQ: ", paste(faltam, collapse = ", "))
  DBI::dbWriteTable(con, "horm", data.frame(proc = cod_hormonio), overwrite = TRUE)
  data_ <- function(col) sprintf("try_strptime(%s, '%%Y%%m%%d')::DATE", col)
  cmp_ <- function(col) sprintf("try_strptime(substr(%s, 1, 6) || '01', '%%Y%%m%%d')::DATE", col)

  # contagens do fluxo: registros por etapa e pacientes distintos via agregação por CNS (transborda para o disco)
  nr <- q(sprintf("SELECT count(*) n0, count(*) FILTER (WHERE AP_CNSPCN IS NOT NULL) n1,
                          count(*) FILTER (WHERE AP_CNSPCN IS NOT NULL AND AP_SEXO = 'F') n2,
                          count(*) FILTER (WHERE AP_CNSPCN IS NOT NULL AND AP_SEXO = 'F' AND %s IS NOT NULL) n3 FROM bruto", cmp_("AP_CMP")))
  np <- q(sprintf("SELECT count(*) c1, count(*) FILTER (WHERE temF) c2, count(*) FILTER (WHERE temFc) c3,
                          count(*) FILTER (WHERE temFM) den, count(*) FILTER (WHERE temF AND temM) disc
                   FROM (SELECT AP_CNSPCN, bool_or(AP_SEXO = 'F') temF, bool_or(AP_SEXO = 'M') temM,
                                bool_or(AP_SEXO IN ('F','M')) temFM, bool_or(AP_SEXO = 'F' AND %s IS NOT NULL) temFc
                         FROM bruto WHERE AP_CNSPCN IS NOT NULL GROUP BY AP_CNSPCN)", cmp_("AP_CMP")))
  contagens <- data.table(registros = as.integer(unlist(nr[c("n0", "n1", "n2", "n3")])),
                          pacientes = as.integer(unlist(np[c("c1", "c1", "c2", "c3")])))
  qual <- list(cns_com_sexo_discordante = as.numeric(np$disc) / as.numeric(np$den))

  # registros elegíveis, com nomes lógicos, datas convertidas e lote do paciente
  sel <- paste(sprintf("%s AS %s", COLS_AQ, names(COLS_AQ)), collapse = ", ")
  x(sprintf("
    CREATE TABLE r AS
    SELECT %s, substr(ARQUIVO, 3, 2) AS uf_arquivo, filename, file_row_number,
           cmp_dt, last_day(cmp_dt) AS fim_cmp,
           %s AS dd_raw, %s AS dt_raw, %s AS dt_ant1,
           hash(AP_CNSPCN) %% %d AS balde
    FROM (SELECT *, %s AS cmp_dt FROM bruto)
    WHERE AP_CNSPCN IS NOT NULL AND AP_SEXO = 'F' AND cmp_dt IS NOT NULL",
    sel, data_("AQ_DTIDEN"), data_("AQ_DTINTR"), data_("AQ_DTINI1"), baldes, cmp_("AP_CMP")))

  for (v in c("dt_diag", "dt_trat")) {
    raw <- if (v == "dt_diag") "dd_raw" else "dt_raw"
    d <- q(sprintf("SELECT count(*) FILTER (WHERE %1$s IS NULL) vazia,
                           count(*) FILTER (WHERE %1$s IS NOT NULL AND %2$s IS NULL) invalida,
                           count(*) FILTER (WHERE %2$s < DATE '2000-01-01') antes_2000,
                           count(*) FILTER (WHERE %2$s > fim_cmp) depois_cmp, count(*) total FROM r", v, raw))
    qual[[paste0("datas_", v)]] <- setNames(as.numeric(unlist(d)), names(d))
  }
  x("CREATE TABLE blocos AS
     SELECT uf_arquivo, cmp_dt, avg(CASE WHEN trat_ant IN ('S','N') THEN 1.0 ELSE 0.0 END) AS prop_sn, count(*) AS n
     FROM r GROUP BY uf_arquivo, cmp_dt")
  qual$trante_blocos <- setDT(q("SELECT uf_arquivo, cmp_dt, prop_sn, n FROM blocos"))[, `:=`(cmp_dt = as.IDate(cmp_dt), n = as.integer(n))]

  primeiro <- paste(sprintf("arg_min(%1$s, rn) FILTER (WHERE %1$s IS NOT NULL) AS %1$s", ATRIB_PACIENTE), collapse = ",\n           ")
  sql_balde <- "
    WITH r2 AS (
      SELECT r.*,
             CASE WHEN dd_raw < DATE '2000-01-01' OR dd_raw > fim_cmp THEN NULL ELSE dd_raw END AS dt_d,
             CASE WHEN dt_raw < DATE '2000-01-01' OR dt_raw > fim_cmp THEN NULL ELSE dt_raw END AS dt_t,
             CASE WHEN b.prop_sn >= 0.95 AND (r.trat_ant = 'S' OR r.dt_ant1 IS NOT NULL) THEN 0
                  WHEN b.prop_sn >= 0.95 AND r.trat_ant = 'N' AND r.dt_ant1 IS NULL THEN 1 END AS q1o,
             (CASE WHEN starts_with(r.proc, '030404') THEN 'P' WHEN starts_with(r.proc, '030405') THEN 'A'
                   WHEN starts_with(r.proc, '030402') THEN 'L' ELSE 'O' END) ||
             (CASE WHEN h.proc IS NOT NULL THEN 'h' ELSE 'q' END) AS lab
      FROM r JOIN blocos b USING (uf_arquivo, cmp_dt) LEFT JOIN horm h ON r.proc = h.proc
      WHERE r.balde = %d),
    r3 AS (
      SELECT *, row_number() OVER w AS rn, lag(lab) OVER w AS lab_ant, first_value(cmp_dt) OVER w AS pcmp
      FROM r2
      WINDOW w AS (PARTITION BY cns ORDER BY cmp_dt, dt_t NULLS LAST, filename, file_row_number))
    SELECT cns,
           %s,
           min(cmp_dt) AS primeira_cmp, max(cmp_dt) AS ultima_cmp,
           min(dt_d) AS dt_diag, min(dt_t) AS dt_trat,
           min(dt_t) FILTER (WHERE tp_apac = '1') AS dt_trat_apac_inicial,
           count(DISTINCT dt_d) AS n_diag_distintos,
           max(CASE WHEN rn = 1 THEN q1o END) AS quimio_primeiro_trat,
           max(CASE WHEN rn = 1 THEN trat_ant END) AS trante_1o_registro,
           count(*) AS n_apacs,
           count(DISTINCT substr(lab, 1, 1)) FILTER (WHERE cmp_dt = pcmp) AS n_finalidades_1a_cmp,
           string_agg(DISTINCT lab, '|' ORDER BY lab) FILTER (WHERE cmp_dt = pcmp) AS rotulos_1a_cmp,
           string_agg(lab, '>' ORDER BY rn) FILTER (WHERE lab_ant IS NULL OR lab <> lab_ant) AS sequencia_finalidades,
           count(*) FILTER (WHERE lab_ant IS NOT NULL AND lab <> lab_ant) AS n_trocas_finalidade
    FROM r3 GROUP BY cns"
  partes <- vector("list", baldes)
  for (b in seq_len(baldes) - 1L) {
    t0 <- Sys.time()
    partes[[b + 1]] <- setDT(q(sprintf(sql_balde, b, primeiro)))
    if (baldes > 1) log(sprintf("    lote %d/%d: %s pacientes (%.0f s)", b + 1, baldes, br(nrow(partes[[b + 1]])),
                                as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  }
  pac <- rbindlist(partes); rm(partes)
  for (v in c("primeira_cmp", "ultima_cmp", "dt_diag", "dt_trat", "dt_trat_apac_inicial")) set(pac, j = v, value = as.IDate(pac[[v]]))
  for (v in c("n_diag_distintos", "quimio_primeiro_trat", "n_apacs", "n_finalidades_1a_cmp", "n_trocas_finalidade"))
    set(pac, j = v, value = as.integer(pac[[v]]))
  setorder(pac, cns)
  rg <- q(sprintf("SELECT min(cmp_dt) a, max(cmp_dt) b, min(%1$s) m0, max(%1$s) m1 FROM r", cmp_("cmp_proc")))
  qual$cmp_atendimento_range <- as.IDate(c(rg$a, rg$b))
  list(pac = pac, contagens = contagens, qual = qual, cmp_min = as.IDate(rg$m0), cmp_max = as.IDate(rg$m1))
}


# ---------------------------------------------------------------- agregação (uma vez) e coorte
agregar <- function(saida, motor = c("duckdb", "datatable"), log = message) {
  motor <- match.arg(motor)
  t0 <- Sys.time()
  cod_h <- codigos_hormonio(saida)
  ag <- if (motor == "duckdb") agregar_duckdb(saida, cod_h, log = log) else agregar_datatable(saida, cod_h)
  ag$cod_hormonio <- cod_h
  log(sprintf("Agregação por paciente (motor %s): %.1f min", motor, as.numeric(difftime(Sys.time(), t0, units = "mins"))))
  ag
}

ROTULO_TIPO <- c(q = "Quimio/terapia-alvo", h = "Hormonioterapia")   # D21

# limite_dias = NA desliga o limite superior do intervalo (sensibilidade v, D24)
construir_coorte <- function(saida, washout_meses = 12, janela_final_meses = 12, limite_dias = 730,
                             motor = c("duckdb", "datatable"), log = message, ag = NULL) {
  if (is.null(ag)) ag <- agregar(saida, motor, log)
  sig <- sigtap(saida); cod_h <- ag$cod_hormonio
  pac <- copy(ag$pac); qual <- ag$qual; cmp_min <- ag$cmp_min; cmp_max <- ag$cmp_max

  fluxo <- list()
  linha <- function(etapa, nivel, registros, pacientes) {
    fluxo[[length(fluxo) + 1]] <<- data.table(etapa = etapa, nivel = nivel, registros = registros, pacientes = pacientes)
    log(sprintf("  %-62s %10s registros | %9s CNS", etapa, if (is.na(registros)) "-" else br(registros), br(pacientes)))
  }
  log(sprintf("Registros APAC C50 lidos: %s", br(ag$contagens$registros[1])))
  for (i in seq_along(ROTULOS_REGISTRO)) linha(ROTULOS_REGISTRO[i], "registro", ag$contagens$registros[i], ag$contagens$pacientes[i])
  passo <- function(etapa, d) linha(etapa, "paciente", NA_integer_, uniqueN(d$cns, na.rm = TRUE))

  log(sprintf("Pacientes distintos (CNS): %s | com 2+ APACs: %s", br(nrow(pac)), pct(mean(pac$n_apacs > 1))))
  qual$pac_varios_diag <- mean(pac$n_diag_distintos > 1)
  qual$meses_seguimento <- quantile(as.numeric(pac$ultima_cmp - pac$primeira_cmp) / DIAS_MES, c(.5, .75, .9, .99))

  # Cobertura observada = meses de PROCESSAMENTO baixados (AP_MVM) (D09)
  inicio_valido <- as.IDate(seq(as.Date(cmp_min), by = sprintf("%d months", washout_meses), length.out = 2)[2])
  fim_valido    <- as.IDate(seq(as.Date(cmp_max), by = sprintf("-%d months", janela_final_meses), length.out = 2)[2])
  log(sprintf("Competências de processamento nos dados (AP_MVM): %s a %s | de atendimento (AP_CMP): %s a %s",
              format(cmp_min, "%m/%Y"), format(cmp_max, "%m/%Y"),
              format(qual$cmp_atendimento_range[1], "%m/%Y"), format(qual$cmp_atendimento_range[2], "%m/%Y")))
  log(sprintf("Janela de diagnósticos analisada: %s a %s (washout de %d meses; %d meses finais excluídos)",
              format(inicio_valido, "%m/%Y"), format(fim_valido, "%m/%Y"), washout_meses, janela_final_meses))

  pac <- pac[primeira_cmp >= inicio_valido]
  passo(sprintf("1ª APAC após o washout de %d meses (casos incidentes)", washout_meses), pac)
  pac <- pac[!is.na(dt_diag) & !is.na(dt_trat)]
  passo("Datas de diagnóstico e de início plausíveis", pac)
  # fim_valido é o 1º dia do último mês da janela; o mês entra inteiro (D25)
  fim_valido_dia <- as.IDate(seq(as.Date(fim_valido), by = "month", length.out = 2)[2] - 1)
  pac <- pac[dt_diag >= inicio_valido & dt_diag <= fim_valido_dia]
  passo("Diagnóstico dentro da janela analisada", pac)
  pac[, atraso_dias := as.integer(dt_trat - dt_diag)]
  qual$intervalo_negativo <- sum(pac$atraso_dias < 0)
  qual$intervalo_acima_limite <- if (is.na(limite_dias)) 0L else sum(pac$atraso_dias > limite_dias)
  pac <- pac[atraso_dias >= 0];               passo("Intervalo diagnóstico-início ≥ 0 dia", pac)
  if (!is.na(limite_dias)) { pac <- pac[atraso_dias <= limite_dias]; passo(sprintf("Intervalo ≤ %d dias", limite_dias), pac) }

  pac[, `:=`(atraso_meses = atraso_dias / DIAS_MES,
             mais_60d = as.integer(atraso_dias > LIMIAR_DIAS),
             mes_diag = as.IDate(format(dt_diag, "%Y-%m-01")),
             ano_diag = year(dt_diag),
             estadio_cat = fcase(estadio %in% c("0", "1"), "0-I", estadio == "2", "II", estadio == "3", "III",
                                 estadio == "4", "IV", default = "Ignorado"),
             idade_anos = fifelse(cod_idade %in% "4", as.integer(idade), NA_integer_),
             fora_municipio = as.integer(substr(mun_res, 1, 6) != substr(mun_est, 1, 6)),
             atraso_dias_apac_inicial = as.integer(dt_trat_apac_inicial - dt_diag),
             finalidade_1a_apac = finalidade_proc(proc),
             hormonioterapia_1a_apac = as.integer(proc %in% cod_h))]
  pac[, tipo_1a_apac := fifelse(hormonioterapia_1a_apac == 1L, ROTULO_TIPO[["h"]], ROTULO_TIPO[["q"]])]
  pac[sig, proc_desc := i.proc_desc, on = "proc"]   # descrição SIGTAP do procedimento da 1ª APAC

  # Grupos e populações de análise (D15, D17, D20-D24)
  pac[, grupo_finalidade := fcase(startsWith(proc, "030404"), "Prévia", startsWith(proc, "030402"), "Paliativa",
                                  startsWith(proc, "030405"), "Adjuvante", default = "Outra")]
  pac[, `:=`(conflito_1a_cmp = as.integer(n_finalidades_1a_cmp > 1),
             estadio_informado = as.integer(estadio_cat != "Ignorado"),
             pop_principal = as.integer(grupo_finalidade == "Prévia" | (grupo_finalidade == "Paliativa" & estadio_cat == "IV")),
             pop_sens_i = as.integer(grupo_finalidade %in% c("Prévia", "Paliativa")),
             pop_secundario = as.integer(grupo_finalidade == "Adjuvante" & tipo_1a_apac == ROTULO_TIPO[["q"]]))]
  pac[, estrato := fcase(grupo_finalidade == "Prévia", "Prévia",
                         grupo_finalidade == "Paliativa" & estadio_cat == "IV", "Paliativa IV",
                         grupo_finalidade == "Paliativa", "Paliativa não IV", default = grupo_finalidade)]
  setkey(pac, cns)
  log(sprintf("Coorte de incidentes: %s pacientes | principal: %s | secundário: %s",
              br(nrow(pac)), br(sum(pac$pop_principal)), br(sum(pac$pop_secundario))))
  list(pac = pac[], fluxo = rbindlist(fluxo), qualidade = qual,
       janela = list(cmp_min = cmp_min, cmp_max = cmp_max, inicio = inicio_valido, fim = fim_valido,
                     washout = washout_meses, limite_dias = limite_dias))
}
