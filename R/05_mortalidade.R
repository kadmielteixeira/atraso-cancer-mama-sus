# 05_mortalidade.R — D42 (pré-especificado no DECISOES.md antes de rodar)
# (a) taxa de mortalidade por C50 em mulheres padronizada por idade (método direto, OMS 2000–2025),
#     Brasil e 5 regiões, 2009–2024 (2025 preliminar sinalizado); tendência por joinpoint (grade, BIC).
# (b) painel ecológico UF × ano: % > 60 dias (coorte principal) vs taxa padronizada t + k, k = 1..5,
#     efeitos fixos de UF e ano, EP robusto agrupado por UF.
# Idempotente: a população do IBGE fica em cache; resultados em resultados/mortalidade/.
suppressMessages({ library(data.table); library(arrow); library(jsonlite); library(sandwich) })
set.seed(20261129)
RAIZ  <- Sys.getenv("DATASUS_MAMA_DADOS", "dados_datasus")   # pasta local dos dados (fora do git)
SAIDA <- "resultados/mortalidade"; dir.create(SAIDA, recursive = TRUE, showWarnings = FALSE)
ANOS_FINAIS <- 2009:2024; ANO_PRELIM <- 2025L

UF_COD <- c(RO=11, AC=12, AM=13, RR=14, PA=15, AP=16, TO=17, MA=21, PI=22, CE=23, RN=24, PB=25, PE=26,
            AL=27, SE=28, BA=29, MG=31, ES=32, RJ=33, SP=35, PR=41, SC=42, RS=43, MS=50, MT=51, GO=52, DF=53)
REGIAO <- c("1"="Norte", "2"="Nordeste", "3"="Sudeste", "4"="Sul", "5"="Centro-Oeste")
GRUPOS <- c(sprintf("%d-%d", seq(0, 80, 5), seq(4, 84, 5)), "85+")
# População-padrão mundial OMS 2000–2025 (Ahmad et al., 2001, tabela 1), % — 85+ = 0,44+0,15+0,04+0,005
W_OMS <- c(8.86, 8.69, 8.60, 8.47, 8.22, 7.93, 7.61, 7.15, 6.59, 6.04, 5.37, 4.55, 3.72, 2.96, 2.21, 1.52, 0.91,
           0.44 + 0.15 + 0.04 + 0.005)
W_OMS <- setNames(W_OMS / sum(W_OMS), GRUPOS)
grupo_de <- function(idade) GRUPOS[pmin(findInterval(idade, seq(0, 85, 5)), 18L)]

# ---------------------------------------------------------------- população (IBGE, SIDRA 7358, rev. 2018)
arq_pop <- file.path(RAIZ, "auxiliar", "ibge_proj2018_mulheres_uf_idade.csv")
if (!file.exists(arq_pop)) {
  meta <- fromJSON("https://servicodados.ibge.gov.br/api/v3/agregados/7358/metadados")
  cl <- meta$classificacoes
  cid <- cl$categorias[[which(cl$id == 287)]]; cano <- cl$categorias[[which(cl$id == 1933)]]
  ini <- suppressWarnings(as.integer(sub(" a .*", "", cid$nome)))
  fim <- suppressWarnings(as.integer(sub("^\\d+ a (\\d+) anos$", "\\1", cid$nome)))
  ids_idade <- cid$id[(!is.na(fim) & fim - ini == 4) | cid$nome %in% c("80 anos ou mais", "90 anos ou mais")]
  ids_ano <- cano$id[cano$nome %in% as.character(2008:2026)]
  url <- sprintf("https://apisidra.ibge.gov.br/values/t/7358/n3/all/v/606/p/all/c2/5/c287/%s/c1933/%s",
                 paste(ids_idade, collapse = ","), paste(ids_ano, collapse = ","))
  x <- as.data.table(fromJSON(url))[-1]
  pop <- x[, .(uf_cod = as.integer(D1C), ano = as.integer(D6N), faixa = D5N, pop = as.numeric(V))]
  fwrite(pop, arq_pop)
}
pop <- fread(arq_pop)
# 2008–2009 (retroprojeção) só têm "80 anos ou mais": divide pelo peso de 80–84 e 85+ da própria UF em 2010
p80 <- pop[faixa == "80 anos ou mais", .(uf_cod, ano, p80 = pop)]
pop <- pop[faixa != "80 anos ou mais"]
fr <- pop[ano == 2010 & faixa %in% c("80 a 84 anos", "85 a 89 anos", "90 anos ou mais"),
          .(f8084 = sum(pop[faixa == "80 a 84 anos"]) / sum(pop)), by = uf_cod]
falta <- pop[faixa == "80 a 84 anos" & is.na(pop), .(uf_cod, ano)]
if (nrow(falta)) {
  falta <- merge(merge(falta, p80, by = c("uf_cod", "ano")), fr, by = "uf_cod")
  pop <- pop[!(paste(uf_cod, ano) %in% falta[, paste(uf_cod, ano)] & faixa %in% c("80 a 84 anos", "85 a 89 anos", "90 anos ou mais"))]
  pop <- rbind(pop, falta[, .(uf_cod, ano, faixa = "80 a 84 anos", pop = p80 * f8084)],
               falta[, .(uf_cod, ano, faixa = "85 a 89 anos", pop = p80 * (1 - f8084))])
}
stopifnot(!anyNA(pop$pop))
pop[, ini := as.integer(sub("^(\\d+).*", "\\1", faixa))]
pop[, grupo := grupo_de(ini)]
pop <- pop[, .(pop = sum(pop)), by = .(uf_cod, ano, grupo)]
stopifnot(pop[, uniqueN(grupo)] == 18, pop[, uniqueN(uf_cod)] == 27)

# ---------------------------------------------------------------- óbitos (SIM)
arqs <- list.files(file.path(RAIZ, "brutos_filtrados", "SIM"), "^DO..\\d{4}\\.parquet$", full.names = TRUE)
arqs <- arqs[as.integer(substr(basename(arqs), 5, 8)) %in% c(ANOS_FINAIS, ANO_PRELIM)]
sim <- rbindlist(lapply(arqs, function(f) {
  d <- as.data.table(read_parquet(f, col_select = c("CAUSABAS", "SEXO", "DTOBITO", "IDADE", "CODMUNRES")))
  d[, arq_ano := as.integer(substr(basename(f), 5, 8))]
}))
sim <- sim[substr(CAUSABAS, 1, 3) == "C50" & SEXO %in% c("2", "F")]
sim[, ano := as.integer(substr(sprintf("%08s", DTOBITO), 5, 8))]
sim[is.na(ano) | !(ano %in% c(ANOS_FINAIS, ANO_PRELIM)), ano := arq_ano]
u <- substr(sim$IDADE, 1, 1); v <- suppressWarnings(as.integer(substr(sim$IDADE, 2, 3)))
sim[, idade := fifelse(u %in% c("0", "1", "2", "3"), 0L, fifelse(u == "4", v, fifelse(u == "5", 100L + v, NA_integer_)))]
sim[, uf_cod := suppressWarnings(as.integer(substr(CODMUNRES, 1, 2)))]
sim[!(uf_cod %in% UF_COD), uf_cod := NA_integer_]
qual <- data.table(total = nrow(sim), idade_ignorada = sim[, sum(is.na(idade))], uf_ignorada = sim[, sum(is.na(uf_cod))])
sim[, grupo := fifelse(is.na(idade), NA_character_, grupo_de(idade))]

# contagens UF × ano × grupo, com idade ignorada redistribuída proporcionalmente dentro de UF × ano
redistribui <- function(d, chaves) {
  conh <- d[!is.na(grupo), .(n = .N), by = c(chaves, "grupo")]
  ign  <- d[is.na(grupo), .(n_ign = .N), by = chaves]
  conh <- merge(conh, ign, by = chaves, all.x = TRUE); conh[is.na(n_ign), n_ign := 0]
  conh[, obitos := n + n_ign * n / sum(n), by = chaves][, .SD, .SDcols = c(chaves, "grupo", "obitos")]
}
ob_uf <- redistribui(sim[!is.na(uf_cod)], c("uf_cod", "ano"))
ob_br <- redistribui(sim, "ano")                 # Brasil inclui residência ignorada

# ---------------------------------------------------------------- taxa padronizada (direta) + IC gama
taxa_padr <- function(ob, pp) {                  # ob, pp: vetores por grupo alinhados a GRUPOS
  w <- W_OMS[GRUPOS]; r <- ob / pp
  tx <- sum(w * r); v <- sum(w^2 * ob / pp^2); wm <- max(w / pp)
  tot <- sum(ob)
  lo <- if (tot > 0) qgamma(0.025, tx^2 / v, scale = v / tx) else 0
  hi <- qgamma(0.975, (tx + wm)^2 / (v + wm^2), scale = (v + wm^2) / (tx + wm))
  list(obitos = tot, taxa = 1e5 * tx, ic_inf = 1e5 * lo, ic_sup = 1e5 * hi, var = 1e10 * v)
}
monta <- function(ob, pp, chaves) {
  g <- CJ(grupo = GRUPOS); base <- merge(pp, ob, by = c(chaves, "grupo"), all.x = TRUE)
  base[is.na(obitos), obitos := 0]
  base[, taxa_padr(obitos[match(GRUPOS, grupo)], pop[match(GRUPOS, grupo)]), by = chaves]
}
pop_uf <- pop[ano %in% c(ANOS_FINAIS, ANO_PRELIM)]
pop_uf[, regiao := REGIAO[substr(uf_cod, 1, 1)]]
ob_uf[, regiao := REGIAO[substr(uf_cod, 1, 1)]]
tx_uf  <- monta(ob_uf[, !"regiao"], pop_uf[, !"regiao"], c("uf_cod", "ano"))
tx_reg <- monta(ob_uf[, .(obitos = sum(obitos)), by = .(regiao, ano, grupo)],
                pop_uf[, .(pop = sum(pop)), by = .(regiao, ano, grupo)], c("regiao", "ano"))
tx_br  <- monta(ob_br, pop_uf[, .(pop = sum(pop)), by = .(ano, grupo)], "ano")
tx_br[, local := "Brasil"]; tx_reg[, local := regiao]
taxas <- rbind(tx_br[, .(local, ano, obitos, taxa, ic_inf, ic_sup, var)],
               tx_reg[, .(local, ano, obitos, taxa, ic_inf, ic_sup, var)])
taxas[, preliminar := ano == ANO_PRELIM]
tx_uf[, preliminar := ano == ANO_PRELIM]
fwrite(taxas, file.path(SAIDA, "taxa_padronizada_brasil_regioes.csv"))
fwrite(tx_uf, file.path(SAIDA, "taxa_padronizada_uf.csv"))

# ---------------------------------------------------------------- joinpoint (grade, WLS em log, BIC)
joinpoint <- function(ano, taxa, var, kmax = 2, min_ponta = 2, min_entre = 2) {
  t <- ano - min(ano); y <- log(taxa); w <- taxa^2 / var    # var(log r) ≈ var(r)/r²
  n <- length(t); cand <- t[(1 + min_ponta):(n - min_ponta)]
  ajusta <- function(tau) {
    X <- cbind(1, t, if (length(tau)) sapply(tau, function(k) pmax(t - k, 0)))
    f <- lm.wfit(X, y, w); rss <- sum(w * f$residuals^2); p <- ncol(X)
    list(tau = tau, X = X, f = f, rss = rss, p = p, bic = n * log(rss / n) + (2 * length(tau) + 2) * log(n))
  }
  mods <- list(ajusta(numeric(0)))
  if (kmax >= 1) for (a in cand) mods[[length(mods) + 1]] <- ajusta(a)
  if (kmax >= 2) for (a in cand) for (b in cand) if (b - a > min_entre) mods[[length(mods) + 1]] <- ajusta(c(a, b))
  best <- mods[[which.min(sapply(mods, `[[`, "bic"))]]
  X <- best$X; f <- best$f; df <- n - best$p - length(best$tau)
  s2 <- best$rss / (n - best$p); V <- s2 * solve(crossprod(X * sqrt(w)))
  b <- f$coefficients; k <- length(best$tau); tq <- qt(0.975, df)
  lim <- c(0, best$tau, max(t)); seg <- list()
  for (j in seq_len(k + 1)) {
    L <- c(0, 1, rep(1, j - 1), rep(0, k - j + 1))
    sl <- sum(L * b); se <- sqrt(drop(t(L) %*% V %*% L))
    seg[[j]] <- data.table(inicio = min(ano) + lim[j], fim = min(ano) + lim[j + 1],
                           apc = 100 * (exp(sl) - 1), apc_inf = 100 * (exp(sl - tq * se) - 1),
                           apc_sup = 100 * (exp(sl + tq * se) - 1), p = 2 * pt(-abs(sl / se), df))
  }
  comp <- diff(lim) / max(t)                                   # AAPC: média das inclinações ponderada
  Lt <- c(0, 1, sapply(seq_len(k), function(j) sum(comp[(j + 1):(k + 1)])))
  sl <- sum(Lt * b); se <- sqrt(drop(t(Lt) %*% V %*% Lt))
  aapc <- data.table(aapc = 100 * (exp(sl) - 1), aapc_inf = 100 * (exp(sl - tq * se) - 1),
                     aapc_sup = 100 * (exp(sl + tq * se) - 1), p = 2 * pt(-abs(sl / se), df))
  list(n_jp = k, joinpoints = min(ano) + best$tau, segmentos = rbindlist(seg), aapc = aapc,
       ajustado = data.table(ano = ano, ajustado = exp(drop(X %*% b))))
}
jp <- lapply(split(taxas[preliminar == FALSE], by = "local"), function(d) joinpoint(d$ano, d$taxa, d$var))
seg <- rbindlist(lapply(names(jp), function(l) jp[[l]]$segmentos[, local := l]))
aapc <- rbindlist(lapply(names(jp), function(l) jp[[l]]$aapc[, `:=`(local = l, n_jp = jp[[l]]$n_jp,
                     joinpoints = paste(jp[[l]]$joinpoints, collapse = ";"))]))
ajust <- rbindlist(lapply(names(jp), function(l) jp[[l]]$ajustado[, local := l]))
fwrite(seg, file.path(SAIDA, "joinpoint_segmentos.csv")); fwrite(aapc, file.path(SAIDA, "joinpoint_aapc.csv"))
fwrite(ajust, file.path(SAIDA, "joinpoint_ajustado.csv"))

# ---------------------------------------------------------------- painel ecológico UF × ano
coorte <- as.data.table(read_parquet(file.path(RAIZ, "coorte_pacientes.parquet"),
                                     col_select = c("uf_res", "ano_diag", "mais_60d", "pop_principal")))
expo <- coorte[pop_principal == 1 & ano_diag %between% c(2009, 2023) & uf_res %in% names(UF_COD),
               .(n = .N, pct60 = 100 * mean(mais_60d)), by = .(uf_res, ano_diag)]
expo[, uf_cod := UF_COD[uf_res]]
popf <- pop[, .(pop_fem = sum(pop)), by = .(uf_cod, ano)]
eco <- rbindlist(lapply(1:5, function(k) {
  d <- merge(expo[, .(uf_cod, ano = ano_diag + k, pct60, n)], tx_uf[preliminar == FALSE, .(uf_cod, ano, taxa)],
             by = c("uf_cod", "ano"))
  d <- merge(d, popf, by = c("uf_cod", "ano"))
  res <- lapply(c(principal = FALSE, ponderado_pop = TRUE), function(pond) {
    m <- if (pond) lm(taxa ~ I(pct60 / 10) + factor(uf_cod) + factor(ano), d, weights = pop_fem)
         else lm(taxa ~ I(pct60 / 10) + factor(uf_cod) + factor(ano), d)
    V <- vcovCL(m, cluster = ~uf_cod, type = "HC1"); b <- coef(m)[2]; se <- sqrt(V[2, 2])
    tq <- qt(0.975, 26)
    data.table(defasagem = k, b = b, ic_inf = b - tq * se, ic_sup = b + tq * se, p = 2 * pt(-abs(b / se), 26),
               n_obs = nrow(d), anos_desfecho = paste(range(d$ano), collapse = "–"))
  })
  rbindlist(res, idcol = "modelo")
}))
fwrite(eco, file.path(SAIDA, "ecologico_defasagens.csv"))
fwrite(expo, file.path(SAIDA, "ecologico_exposicao_uf_ano.csv"))

# ---------------------------------------------------------------- resumo
sink(file.path(SAIDA, "resumo_mortalidade.txt"))
cat("D42 — mortalidade por câncer de mama (C50), mulheres\n\nQualidade SIM (", min(ANOS_FINAIS), "–", ANO_PRELIM, "):\n")
print(qual)
cat("\nTaxas padronizadas (OMS, por 100 mil):\n"); print(taxas[, .(local, ano, obitos = round(obitos), taxa = round(taxa, 2),
     ic = sprintf("%.2f–%.2f", ic_inf, ic_sup), preliminar)])
cat("\nJoinpoint — segmentos:\n"); print(seg); cat("\nAAPC 2009–2024:\n"); print(aapc)
cat("\nEcológico (Δ taxa por +10 pp na % > 60 dias; EF de UF e ano; EP agrupado por UF):\n"); print(eco)
sink()
cat(readLines(file.path(SAIDA, "resumo_mortalidade.txt")), sep = "\n")
