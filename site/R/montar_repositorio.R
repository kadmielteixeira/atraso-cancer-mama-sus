# site/R/montar_repositorio.R — monta a pasta do repositório PÚBLICO (sem slides, sem tese, sem dados individuais).
# Uso (da raiz do projeto): Rscript site/R/montar_repositorio.R <pasta_destino>
# Copia: código R (pipeline, ML, mortalidade, site), relatórios técnicos, DECISOES.md, renv.lock e o site (com os CSVs agregados).
# Caminhos locais nos textos são trocados por marcadores. Depois, rode site/R/auditoria.R na pasta destino.
dest <- commandArgs(TRUE)[1]; stopifnot(!is.na(dest))
dir.create(dest, recursive = TRUE, showWarnings = FALSE)
copiar <- function(de, para = de) { alvo <- file.path(dest, para); dir.create(dirname(alvo), recursive = TRUE, showWarnings = FALSE); stopifnot(file.copy(de, alvo, overwrite = TRUE)) }
limpar_texto <- function(f) {
  l <- readLines(f, warn = FALSE, encoding = "UTF-8")
  l <- gsub("<pasta-local>", "<DATASUS_MAMA_DADOS>", l)
  l <- gsub("<pasta-local> `'\")]*", "<biblioteca-renv-local>", l)
  l <- gsub("C:[/\\\\]+Users[/\\\\]+[^ `'\")]*", "<pasta-local>", l)
  l <- gsub("OneDrive[/\\\\]Documents[/\\\\]", "", l)
  writeLines(l, f, useBytes = TRUE)
}
# código
for (f in list.files("R", "\\.R$", full.names = TRUE)) copiar(f)
for (f in list.files("ml", "\\.(R|md)$", full.names = TRUE)) copiar(f)
copiar("resultados/RELATORIO_ETAPA3.md")
copiar("DECISOES.md"); copiar("renv.lock"); copiar("renv/activate.R"); copiar("renv/settings.json"); copiar(".Rprofile")
# site (fontes + dados agregados), sem a pasta gerada
sf <- list.files("site", recursive = TRUE, all.files = FALSE)
sf <- sf[!grepl("^(_site|\\.quarto|_freeze|repo_extra)/|_files/|^teste", sf)]
for (f in sf) copiar(file.path("site", f))
# arquivos só do repositório público
copiar("site/repo_extra/README.md", "README.md"); copiar("site/repo_extra/LICENSE", "LICENSE")
copiar("site/repo_extra/LICENSE-dados.md", "LICENSE-dados.md"); copiar("site/repo_extra/gitignore.txt", ".gitignore")
# limpeza de caminhos locais em todos os textos copiados
txt <- list.files(dest, "\\.(R|md|qmd|yml|json|js)$", recursive = TRUE, full.names = TRUE)
txt <- txt[!grepl("/site/dados/", txt)]
invisible(lapply(txt, limpar_texto))
cat("Arquivos copiados:", length(list.files(dest, recursive = TRUE)), "\n")
