# 10_clusters.R - agrupamento dos estabelecimentos por características estruturais e de case mix (D27).
# Entradas (NÃO inclui a taxa de atraso): volume, habilitação, natureza, região do estabelecimento, % estádio IV, % hormonioterapia.
# PAM com distância de Gower; k por silhueta (2-8); estabilidade por bootstrap (fpc::clusterboot, Jaccard).
# Depois, compara a taxa de atraso entre os clusters. Uso (da raiz): Rscript ml/10_clusters.R <saida>
source("ml/funcoes_ml.R")
suppressPackageStartupMessages({ library(cluster); library(ggplot2) })
a <- commandArgs(TRUE); saida <- a[1]; dout <- "ml/saidas"; dfig <- "ml/figuras"
variante <- if (length(a) > 1) a[2] else "aprovada"     # "aprovada" (com região) ou "sem_regiao" (região só como descritor)
suf <- if (variante == "aprovada") "" else paste0("_", variante)
b <- carregar_base(saida)
pac <- as.data.table(arrow::read_parquet(file.path(saida, "coorte_pacientes.parquet"), col_select = c("cns", "mun_est")))
b[pac, uf_est := substr(i.mun_est, 1, 2), on = "cns"]
UFR <- c("1" = "Norte", "2" = "Nordeste", "3" = "Sudeste", "4" = "Sul", "5" = "Centro-Oeste")
moda <- function(x) names(sort(table(x), decreasing = TRUE))[1]
h <- b[, .(n_pacientes = .N, volume = as.numeric(median(volume_ano_anterior)), habilitacao = moda(as.character(habilitacao)),
           natureza = moda(as.character(natureza)), regiao_est = UFR[substr(moda(uf_est), 1, 1)],
           pct_estadio_iv = mean(estadio == "IV"), pct_hormonio = mean(tipo == "Hormonioterapia"),
           taxa_atraso = mean(y)), by = cnes]
MIN_N <- 30
hh <- h[n_pacientes >= MIN_N]
cat(sprintf("Estabelecimentos: %d no total; %d com >= %d pacientes (%s das pacientes) entram no agrupamento\n",
            nrow(h), nrow(hh), MIN_N, pct(sum(hh$n_pacientes) / sum(h$n_pacientes))))
X <- hh[, .(log_volume = log1p(volume), habilitacao = factor(habilitacao), natureza = factor(natureza), regiao_est = factor(regiao_est),
            pct_estadio_iv, pct_hormonio)]
if (variante == "sem_regiao") X[, regiao_est := NULL]
cat("Variante:", variante, "| entradas:", paste(names(X), collapse = ", "), "\n")
D <- daisy(X, metric = "gower")
sil <- rbindlist(lapply(2:12, function(k) { set.seed(SEED); p <- pam(D, k, diss = TRUE); data.table(k = k, silhueta_media = p$silinfo$avg.width) }))
cat("Silhueta média por k:\n"); print(sil)
k <- sil[which.max(silhueta_media), k]
set.seed(SEED); p <- pam(D, k, diss = TRUE); hh[, cluster := factor(p$clustering)]
set.seed(SEED)
cb <- fpc::clusterboot(D, B = 200, distances = TRUE, clustermethod = fpc::pamkCBI, krange = k, diss = TRUE, count = FALSE, showplots = FALSE)
# clusterboot numera os clusters na ordem do seu próprio pamk; casamos pelo agrupamento de referência (cb$partition)
mapa <- table(ref = cb$partition, pam = p$clustering); ordem <- apply(mapa, 1, which.max)
estab <- data.table(cluster = factor(ordem), jaccard_bootstrap = cb$bootmean, recuperado_em = cb$bootrecover, dissolvido_em = cb$bootbrd, B = 200)
cat(sprintf("k escolhido = %d. Estabilidade (Jaccard médio; > 0,75 estável, 0,6-0,75 padrão, < 0,6 instável):\n", k)); print(estab)
perfil <- hh[, .(n_estab = .N, pacientes = sum(n_pacientes), volume_mediana = median(volume),
                 habilitacao_moda = moda(habilitacao), pct_CACON = mean(habilitacao == "CACON"), natureza_moda = moda(natureza),
                 pct_publica = mean(natureza == "Pública"), regiao_moda = moda(regiao_est),
                 pct_estadio_iv = weighted.mean(pct_estadio_iv, n_pacientes), pct_hormonio = weighted.mean(pct_hormonio, n_pacientes),
                 atraso_ponderado = weighted.mean(taxa_atraso, n_pacientes), atraso_mediana_estab = median(taxa_atraso),
                 atraso_p25 = quantile(taxa_atraso, .25), atraso_p75 = quantile(taxa_atraso, .75)), keyby = cluster]
perfil <- merge(perfil, estab, by.x = "cluster", by.y = "cluster")
fwrite(perfil, file.path(dout, paste0("clusters_perfil", suf, ".csv"))); fwrite(hh, file.path(dout, paste0("clusters_estabelecimentos", suf, ".csv"))); fwrite(sil, file.path(dout, paste0("clusters_silhueta", suf, ".csv")))
cat("\n== Perfil dos clusters (atraso calculado DEPOIS do agrupamento)\n"); print(perfil[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 3) else x)])
kw <- kruskal.test(taxa_atraso ~ cluster, data = hh); cat(sprintf("Kruskal-Wallis da taxa de atraso entre clusters: p = %.4g\n", kw$p.value))
g <- ggplot(hh, aes(cluster, taxa_atraso, size = n_pacientes)) + geom_boxplot(aes(group = cluster), outlier.shape = NA, width = .5, linewidth = .4) + geom_jitter(width = .15, alpha = .4) +
  scale_y_continuous(labels = scales::label_percent(decimal.mark = ",")) +
  labs(title = "Taxa de início > 60 dias por cluster de estabelecimentos", subtitle = sprintf("PAM/Gower, k = %d; atraso não usado no agrupamento. Pontos = estabelecimentos", k),
       x = "Cluster", y = "Pacientes com início > 60 dias", size = "Pacientes") + theme_minimal(base_size = 10)
ggsave(file.path(dfig, paste0("clusters_atraso", suf, ".png")), g, width = 9, height = 5, dpi = 150, bg = "white")
