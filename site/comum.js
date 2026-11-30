// comum.js — funções, cores e componentes compartilhados pelas páginas (identidade visual da apresentação).
// JavaScript puro: usa d3 e Observable Plot carregados por <script> (sem servidor, sem OJS).
(function () {
  const AZ = "#1F4E9A", LA = "#E07B00", CZ = "#6B6B6B", CINZA = "#E6E6E6";

  const nf = d => new Intl.NumberFormat("pt-BR", { minimumFractionDigits: d, maximumFractionDigits: d });
  const NF = [nf(0), nf(1), nf(2), nf(3)];
  const f0 = v => v == null || isNaN(v) ? "—" : NF[0].format(v);
  const f1 = v => v == null || isNaN(v) ? "—" : NF[1].format(v);
  const f2 = v => v == null || isNaN(v) ? "—" : NF[2].format(v);
  const f3 = v => v == null || isNaN(v) ? "—" : NF[3].format(v);
  const pct = v => v == null || isNaN(v) ? "protegido" : NF[1].format(v) + "%";

  const PERIODOS = ["Total", "2009–2013", "2014–2018", "2019–2021", "2022–2025"];
  const TIPOS = ["Todos", "Quimio/terapia-alvo", "Hormonioterapia"];
  const FINS = ["Todos", "Prévia", "Paliativa estádio IV"];
  const REGIOES = ["Norte", "Nordeste", "Centro-Oeste", "Sudeste", "Sul"];
  const UF_NOME = { AC: "Acre", AL: "Alagoas", AM: "Amazonas", AP: "Amapá", BA: "Bahia", CE: "Ceará", DF: "Distrito Federal",
    ES: "Espírito Santo", GO: "Goiás", MA: "Maranhão", MG: "Minas Gerais", MS: "Mato Grosso do Sul", MT: "Mato Grosso", PA: "Pará",
    PB: "Paraíba", PE: "Pernambuco", PI: "Piauí", PR: "Paraná", RJ: "Rio de Janeiro", RN: "Rio Grande do Norte", RO: "Rondônia",
    RR: "Roraima", RS: "Rio Grande do Sul", SC: "Santa Catarina", SE: "Sergipe", SP: "São Paulo", TO: "Tocantins" };
  const UF_REGIAO = { RO: "Norte", AC: "Norte", AM: "Norte", RR: "Norte", PA: "Norte", AP: "Norte", TO: "Norte", MA: "Nordeste", PI: "Nordeste",
    CE: "Nordeste", RN: "Nordeste", PB: "Nordeste", PE: "Nordeste", AL: "Nordeste", SE: "Nordeste", BA: "Nordeste", MG: "Sudeste", ES: "Sudeste",
    RJ: "Sudeste", SP: "Sudeste", PR: "Sul", SC: "Sul", RS: "Sul", MS: "Centro-Oeste", MT: "Centro-Oeste", GO: "Centro-Oeste", DF: "Centro-Oeste" };

  // lê um CSV de dados/ como texto e converte as colunas numéricas indicadas (preserva códigos com zeros à esquerda)
  async function carregar(nome, numericas) {
    const rows = await d3.csv("dados/" + nome + ".csv");
    const cols = numericas || [];
    rows.forEach(r => cols.forEach(c => { const v = r[c]; r[c] = (v === "" || v === undefined || v === "NA") ? null : +v; }));
    return rows;
  }
  // GeoJSON RFC 7946 (anti-horário) -> orientação esperada pelo d3 (horário): inverte anéis quando a área "dá a volta" no globo
  function reorientar(gj) {
    gj.features.forEach(f => { const g = f.geometry; if (!g) return;
      const polis = g.type === "Polygon" ? [g.coordinates] : g.type === "MultiPolygon" ? g.coordinates : [];
      polis.forEach(p => { if (d3.geoArea({ type: "Polygon", coordinates: p }) > 2 * Math.PI) p.forEach(r => r.reverse()); }); });
    return gj;
  }
  const json = async nome => { const j = await d3.json("dados/" + nome); return j && j.features ? reorientar(j) : j; };
  const el = id => document.getElementById(id);

  // ---------- controles ----------
  function controle(id, rotulo, input) {
    const box = el(id); box.innerHTML = ""; box.classList.add("ctrl");
    const lab = document.createElement("label"); lab.textContent = rotulo; box.appendChild(lab); box.appendChild(input);
    return input;
  }
  function select(id, rotulo, opcoes, valor, aoMudar) {
    const s = document.createElement("select"); s.className = "form-select form-select-sm";
    opcoes.forEach(o => { const op = document.createElement("option"); const v = typeof o === "object" ? o.v : o;
      op.value = v; op.textContent = typeof o === "object" ? o.t : o; if (v === valor) op.selected = true; s.appendChild(op); });
    s.addEventListener("change", () => aoMudar(s.value)); controle(id, rotulo, s); return s;
  }
  function radio(id, rotulo, opcoes, valor, aoMudar) {
    const box = document.createElement("div"); box.className = "radios";
    opcoes.forEach((o, i) => { const lb = document.createElement("label"); const r = document.createElement("input");
      r.type = "radio"; r.name = id + "_r"; r.value = o; r.checked = o === valor; r.addEventListener("change", () => aoMudar(o));
      lb.appendChild(r); lb.appendChild(document.createTextNode(" " + o)); box.appendChild(lb); });
    controle(id, rotulo, box); return box;
  }
  function texto(id, rotulo, placeholder, sugestoes, aoMudar) {
    const i = document.createElement("input"); i.type = "search"; i.className = "form-control form-control-sm"; i.placeholder = placeholder;
    i.setAttribute("autocomplete", "off");
    if (sugestoes) { const dl = document.createElement("datalist"); dl.id = id + "_dl"; i.setAttribute("list", dl.id);
      sugestoes.forEach(s => { const o = document.createElement("option"); o.value = s; dl.appendChild(o); }); el(id).after(dl); }
    i.addEventListener("input", () => aoMudar(i.value)); controle(id, rotulo, i); return i;
  }
  function caixaSel(id, rotulo, valor, aoMudar) {
    const c = document.createElement("input"); c.type = "checkbox"; c.checked = valor; c.addEventListener("change", () => aoMudar(c.checked));
    const lb = document.createElement("label"); lb.className = "chk"; lb.appendChild(c); lb.appendChild(document.createTextNode(" " + rotulo));
    const box = el(id); box.innerHTML = ""; box.classList.add("ctrl"); box.appendChild(lb); return c;
  }

  // ---------- gráficos ----------
  function desenhar(id, fig) { const box = el(id); box.innerHTML = ""; box.appendChild(fig); return fig; }
  const largura = id => { const e = el(id); const w = e.clientWidth || (e.parentElement && e.parentElement.clientWidth) || 700; return Math.max(280, Math.min(w, 1000)); };

  // ---------- tabela ordenável com busca ----------
  function tabela(id, linhas, colunas, opts) {
    const o = Object.assign({ ordem: null, desc: true, busca: true, max: 15 }, opts || {});
    const box = el(id); box.innerHTML = ""; box.classList.add("tabwrap");
    let ordem = o.ordem, desc = o.desc, filtro = "", mostrar = o.max;
    let inp = null;
    if (o.busca) { inp = document.createElement("input"); inp.type = "search"; inp.placeholder = "Filtrar a tabela…";
      inp.className = "form-control form-control-sm mb-2"; box.appendChild(inp); inp.addEventListener("input", () => { filtro = inp.value.toLowerCase(); mostrar = o.max; corpo(); }); }
    const info = document.createElement("div"); info.className = "fonte"; box.appendChild(info);
    const t = document.createElement("table"); t.className = "table table-sm tab-dados"; box.appendChild(t);
    const mais = document.createElement("button"); mais.className = "btn btn-sm btn-outline-primary"; mais.textContent = "Mostrar mais";
    mais.addEventListener("click", () => { mostrar += 30; corpo(); }); box.appendChild(mais);
    const th = document.createElement("thead"); const trh = document.createElement("tr"); th.appendChild(trh); t.appendChild(th);
    const tb = document.createElement("tbody"); t.appendChild(tb);
    colunas.forEach(c => { const h = document.createElement("th"); h.textContent = c.t; h.style.cursor = "pointer"; if (c.num) h.style.textAlign = "right";
      h.addEventListener("click", () => { if (ordem === c.k) desc = !desc; else { ordem = c.k; desc = !!c.num; } corpo(); }); trh.appendChild(h); c._h = h; });
    function corpo() {
      let ls = linhas;
      if (filtro) ls = ls.filter(r => colunas.some(c => String(r[c.k] == null ? "" : r[c.k]).toLowerCase().includes(filtro)));
      if (ordem) ls = ls.slice().sort((a, b) => { const x = a[ordem], y = b[ordem];
        if (x == null && y == null) return 0; if (x == null) return 1; if (y == null) return -1;
        const r = typeof x === "number" ? x - y : String(x).localeCompare(String(y), "pt-BR"); return desc ? -r : r; });
      colunas.forEach(c => { c._h.textContent = c.t + (ordem === c.k ? (desc ? " ▾" : " ▴") : ""); });
      tb.innerHTML = "";
      ls.slice(0, mostrar).forEach(r => { const tr = document.createElement("tr");
        colunas.forEach(c => { const td = document.createElement("td"); const v = r[c.k];
          if (c.html) td.innerHTML = c.html(r); else td.textContent = c.f ? c.f(v, r) : (v == null ? "—" : v);
          if (c.num) td.style.textAlign = "right"; tr.appendChild(td); }); tb.appendChild(tr); });
      info.textContent = ls.length + " linhas" + (ls.length > mostrar ? ` (mostrando ${mostrar})` : "");
      mais.style.display = ls.length > mostrar ? "" : "none";
    }
    corpo();
    return { atualizar: novas => { linhas = novas; corpo(); } };
  }

  function html(id, s) { el(id).innerHTML = s; }

  // nomes legíveis dos termos dos modelos
  const ROTULO = {
    "tipoHormonioterapia": "Hormonioterapia (vs quimio/terapia-alvo)", "finalidadePaliativa IV": "Paliativa estádio IV (vs prévia)",
    "estadio0-I": "Estádio 0–I (vs III)", "estadioII": "Estádio II (vs III)", "estadioIV": "Estádio IV (vs III)",
    "raca_corParda": "Raça/cor parda (vs branca)", "raca_corPreta": "Raça/cor preta (vs branca)", "raca_corAmarela": "Raça/cor amarela (vs branca)",
    "raca_corIndígena": "Raça/cor indígena (vs branca)", "raca_corNão informado": "Raça/cor não informada (vs branca)",
    "habilitacaoUNACON": "UNACON (vs CACON)", "habilitacaoComplexo hospitalar": "Complexo hospitalar (vs CACON)",
    "habilitacaoOutros/sem habilitação": "Sem habilitação oncológica (vs CACON)", "naturezaPrivada sem fins lucrativos": "Filantrópico (vs público)",
    "naturezaPrivada empresarial": "Privado empresarial (vs público)", "naturezaNão localizado": "Natureza não localizada (vs público)",
    "fora_municipio": "Fora do município de residência", "log_dist": "Distância (log)", "idade 70 vs 50": "Idade 70 vs 50 anos",
    "idade 35 vs 50": "Idade 35 vs 50 anos", "volume p75 vs p50": "Volume do hospital p75 vs p50", "volume p25 vs p50": "Volume do hospital p25 vs p50",
    "ano 2018 vs 2014": "Ano 2018 vs 2014", "ano 2010 vs 2014": "Ano 2010 vs 2014",
    "her2": "HER2 positivo (inferido)", "l_carga": "Carga recente do hospital (log)", "carga_sem_hist": "Hospital sem histórico de carga",
    "janela_incompleta": "Janela de histórico incompleta", "l_n_onc": "Nº de oncologistas clínicos (log)", "l_pac_onc": "Pacientes por oncologista (log)",
    "sem_onc": "Hospital sem oncologista clínico no CNES", "l_pop": "População do município (log)", "l_dist_prox": "Distância ao habilitado mais próximo (log)",
    "l_n_estab_rs": "Nº de habilitados na região de saúde (log)", "idhm": "IDHM (por 1 unidade)", "lg_taxa_hosp": "Taxa de atraso do hospital no ano anterior (logit)",
    "hosp_sem_hist": "Hospital sem histórico", "lg_taxa_rs": "Taxa de atraso da região de saúde (logit)", "rs_sem_hist": "Região de saúde sem histórico"
  };
  const rot = t => ROTULO[t] || t;

  // janelas (modais) simples: abrem por botão, fecham com ×, Esc ou clique fora
  function abrirModal(id) { const m = el(id); if (!m) return; m.classList.add("aberto"); m.setAttribute("aria-hidden", "false");
    const b = m.querySelector(".fechar"); if (b) b.focus(); }
  function fecharModal(m) { m.classList.remove("aberto"); m.setAttribute("aria-hidden", "true"); }
  document.addEventListener("click", e => {
    const t = e.target.closest ? e.target.closest("[data-abrir]") : null; if (t) { e.preventDefault(); abrirModal(t.getAttribute("data-abrir")); }
    if (e.target.classList && e.target.classList.contains("s60-modal")) fecharModal(e.target);
    const f = e.target.closest ? e.target.closest(".s60-modal .fechar") : null; if (f) fecharModal(f.closest(".s60-modal"));
  });
  document.addEventListener("keydown", e => { if (e.key === "Escape") document.querySelectorAll(".s60-modal.aberto").forEach(fecharModal); });

  // "Copiar link" (barra superior): copia o endereço atual, com o estado do painel
  function avisar(msg) { let a = el("s60-aviso"); if (!a) { a = document.createElement("div"); a.id = "s60-aviso"; a.setAttribute("role", "status"); document.body.appendChild(a); }
    a.textContent = msg; a.classList.add("visivel"); clearTimeout(a._t); a._t = setTimeout(() => a.classList.remove("visivel"), 2200); }
  document.addEventListener("click", e => {
    const a = e.target.closest ? e.target.closest('a[href$="#copiar-link"]') : null; if (!a) return;
    e.preventDefault(); const url = location.href.split("#copiar-link")[0];
    (navigator.clipboard ? navigator.clipboard.writeText(url) : Promise.reject()).then(() => avisar("Link copiado"), () => { prompt("Copie o link:", url); });
  });

  // várias vistas num mesmo espaço de gráfico (chips): mostra uma e redesenha
  function vistas(id, opcoes) {
    const box = el(id); box.innerHTML = ""; box.className = "chips"; box.setAttribute("role", "tablist");
    opcoes.forEach((o, i) => { const b = document.createElement("button"); b.type = "button"; b.className = "chip" + (i === 0 ? " ativo" : ""); b.textContent = o.t;
      b.setAttribute("role", "tab"); b.addEventListener("click", () => { box.querySelectorAll(".chip").forEach(c => c.classList.remove("ativo")); b.classList.add("ativo"); mostrar(i); });
      box.appendChild(b); });
    function mostrar(i) { opcoes.forEach((o, j) => o.ids.forEach(x => { const e = el(x); if (e) e.style.display = j === i ? "" : "none"; }));
      window.dispatchEvent(new Event("resize")); }
    mostrar(0);
  }

  window.S60 = { AZ, LA, CZ, CINZA, f0, f1, f2, f3, pct, PERIODOS, TIPOS, FINS, REGIOES, UF_NOME, UF_REGIAO,
    carregar, json, el, select, radio, texto, caixaSel, desenhar, largura, tabela, html, ROTULO, rot, abrirModal, vistas, avisar };
})();
