# Construit `docs/parite-visuelle.html` depuis `docs/parite-visuelle.json`.
#
# La page est AUTONOME : les captures y sont inlinées en JPEG réduits (data:
# URI), pour qu'une seule URL suffise au verdict du matin — aucune image à
# résoudre, aucun CDN à joindre.
#
#   bundle exec ruby script/parite_visuelle_page.rb
require "json"
require "base64"
require "fileutils"

ROOT      = File.expand_path("..", __dir__)
MANIFESTE = File.join(ROOT, "docs", "parite-visuelle.json")
SORTIE    = File.join(ROOT, "docs", "parite-visuelle.html")
CACHE     = File.join(ROOT, "tmp", "parite-visuelle-vignettes")
LARGEUR   = 900 # px — assez pour lire une composition, pas pour compter les pixels

FileUtils.mkdir_p(CACHE)

def vignette(chemin_relatif)
  source = File.join(ROOT, chemin_relatif)
  return nil unless File.exist?(source)

  cible = File.join(CACHE, chemin_relatif.gsub("/", "_").sub(/\.png\z/, ".jpg"))
  if !File.exist?(cible) || File.mtime(source) > File.mtime(cible)
    # `sips` est natif macOS : pas de dépendance à installer pour une vignette.
    system("sips", "-s", "format", "jpeg", "-s", "formatOptions", "72",
           "-Z", LARGEUR.to_s, source, "--out", cible,
           out: File::NULL, err: File::NULL) or return nil
  end
  "data:image/jpeg;base64,#{Base64.strict_encode64(File.binread(cible))}"
end

# Le statut sert de classe CSS : « en cours » deviendrait DEUX classes.
def slug(texte)
  texte.to_s.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")
end

def echapper(texte)
  texte.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub('"', "&quot;")
end

manifeste = JSON.parse(File.read(MANIFESTE))
manquantes = []

blocs = manifeste["etats"].map do |etat|
  captures = etat["captures"].map do |c|
    uri = vignette(c["fichier"])
    manquantes << c["fichier"] if uri.nil?
    next %(<figure class="shot shot--absente"><figcaption>#{echapper(c['legende'])} — capture absente</figcaption></figure>) if uri.nil?

    %(<figure class="shot"><img src="#{uri}" alt="#{echapper(c['legende'])}" loading="lazy">) +
      %(<figcaption>#{echapper(c['legende'])}</figcaption></figure>)
  end.join("\n")

  compteurs = etat["compteurs"].map do |c|
    %(<tr><th scope="row">#{echapper(c['nom'])}</th>) +
      %(<td class="num num--avant">#{echapper(c['avant'])}</td>) +
      %(<td class="num num--apres">#{echapper(c['apres'])}</td>) +
      %(<td class="num num--eux">#{echapper(c['eux'])}</td></tr>)
  end.join("\n")

  diffs = etat["diffs"].map { |d| "<li>#{echapper(d)}</li>" }.join("\n")

  <<~HTML
    <section class="etat" id="#{echapper(etat['id'])}">
      <header class="etat__tete">
        <p class="eyebrow"><span class="outil">#{echapper(etat['outil'])}</span> · #{echapper(etat['id'])}</p>
        <h2>#{echapper(etat['titre'])}</h2>
        <p class="statut statut--#{slug(etat['statut'])}">#{echapper(etat['statut'])}</p>
      </header>

      <div class="prose">
        <p class="intention"><span class="etiq">Intention</span>#{echapper(etat['intention'])}</p>
        <p class="defaut"><span class="etiq">Le défaut</span>#{echapper(etat['defaut'])}</p>
      </div>

      <div class="tableau-enveloppe">
        <table class="compteurs">
          <caption>Les compteurs, mesurés — jamais estimés</caption>
          <thead><tr><th scope="col">Grandeur</th><th scope="col">Avant</th><th scope="col">Après</th><th scope="col">Chez eux</th></tr></thead>
          <tbody>#{compteurs}</tbody>
        </table>
      </div>

      <div class="shots">#{captures}</div>

      <p class="preuve"><span class="etiq">Preuve</span>#{echapper(etat['preuve'])}</p>

      <div class="reste">
        <h3>Ce qui diffère encore</h3>
        <ul>#{diffs}</ul>
      </div>
    </section>
  HTML
end

index = manifeste["etats"].map do |e|
  %(<li><a href="##{echapper(e['id'])}"><span>#{echapper(e['outil'])} · #{echapper(e['titre'])}</span>) +
    %(<em class="statut statut--#{slug(e['statut'])}">#{echapper(e['statut'])}</em></a></li>)
end.join("\n")

html = <<~HTML
  <title>#{echapper(manifeste['titre'])}</title>
  <style>
  /* Tokens dérivés du design system Terranova (Humus & Prune). Les webfonts du
     produit (EB Garamond, Instrument Sans) ne peuvent pas être chargées ici :
     la page est servie sous une CSP qui bloque tout hôte externe. On choisit
     donc explicitement une paire système proche d'esprit plutôt que de risquer
     un repli silencieux. */
  :root {
    --fond:        #faf8f5;
    --panneau:     #ffffff;
    --encre:       #332d25;
    --encre-douce: #6e6355;
    --filet:       #dbd3c9;
    --prune:       #5b5781;
    --prune-pale:  #f4f3f8;
    --avant:       #a8543a;
    --apres:       #3f6f4a;
    --serif: "Iowan Old Style", "Palatino Linotype", Palatino, Georgia, "Times New Roman", serif;
    --sans:  ui-sans-serif, system-ui, -apple-system, "Segoe UI", Helvetica, Arial, sans-serif;
    --mono:  ui-monospace, SFMono-Regular, "SF Mono", Menlo, Consolas, monospace;
  }
  @media (prefers-color-scheme: dark) {
    :root {
      --fond: #17130f; --panneau: #221c17; --encre: #ede9e3; --encre-douce: #b3a898;
      --filet: #3a322a; --prune: #a79fce; --prune-pale: #2a2438;
      --avant: #d98d72; --apres: #86b894;
    }
  }
  :root[data-theme="dark"] {
    --fond: #17130f; --panneau: #221c17; --encre: #ede9e3; --encre-douce: #b3a898;
    --filet: #3a322a; --prune: #a79fce; --prune-pale: #2a2438;
    --avant: #d98d72; --apres: #86b894;
  }
  :root[data-theme="light"] {
    --fond: #faf8f5; --panneau: #ffffff; --encre: #332d25; --encre-douce: #6e6355;
    --filet: #dbd3c9; --prune: #5b5781; --prune-pale: #f4f3f8;
    --avant: #a8543a; --apres: #3f6f4a;
  }

  body { margin: 0; background: var(--fond); color: var(--encre); font-family: var(--sans);
         font-size: 16px; line-height: 1.55; -webkit-font-smoothing: antialiased; }
  .page { max-width: 62rem; margin: 0 auto; padding: 3rem 1.25rem 6rem; display: flex; flex-direction: column; gap: 3.5rem; }

  .tete h1 { font-family: var(--serif); font-size: clamp(2rem, 4.5vw, 2.9rem); line-height: 1.1;
             margin: 0 0 .75rem; font-weight: 600; text-wrap: balance; }
  .tete p { margin: 0; max-width: 46rem; color: var(--encre-douce); }
  .tete .horodatage { margin-top: 1rem; font-family: var(--mono); font-size: .8125rem; color: var(--encre-douce); }

  .sommaire { border-top: 1px solid var(--filet); border-bottom: 1px solid var(--filet); padding: .5rem 0; }
  .sommaire ul { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; }
  .sommaire a { display: flex; align-items: baseline; justify-content: space-between; gap: 1rem;
                padding: .55rem .25rem; color: inherit; text-decoration: none; border-bottom: 1px solid var(--filet); }
  .sommaire li:last-child a { border-bottom: 0; }
  .sommaire a:hover { background: var(--prune-pale); }
  .sommaire a:focus-visible { outline: 2px solid var(--prune); outline-offset: 2px; }

  .etat { display: flex; flex-direction: column; gap: 1.5rem; }
  .etat__tete { display: flex; align-items: baseline; gap: .75rem; flex-wrap: wrap;
                border-top: 3px solid var(--prune); padding-top: 1rem; }
  .etat__tete h2 { font-family: var(--serif); font-size: 1.75rem; font-weight: 600; margin: 0; flex: 1 1 auto; }
  .eyebrow { margin: 0; flex-basis: 100%; font-family: var(--mono); font-size: .75rem;
             letter-spacing: .09em; text-transform: uppercase; color: var(--encre-douce); }
  .eyebrow .outil { color: var(--prune); font-weight: 700; }

  .statut { margin: 0; font-family: var(--mono); font-size: .72rem; letter-spacing: .06em;
            text-transform: uppercase; padding: .18rem .5rem; border-radius: 2px; white-space: nowrap; }
  .statut--livre   { background: var(--apres); color: var(--panneau); }
  .statut--en-cours { background: var(--avant); color: var(--panneau); }
  .statut--ouvert   { background: transparent; color: var(--encre-douce); border: 1px solid var(--filet); }

  .prose { display: flex; flex-direction: column; gap: .85rem; max-width: 46rem; }
  .prose p { margin: 0; }
  .etiq { display: block; font-family: var(--mono); font-size: .7rem; letter-spacing: .1em;
          text-transform: uppercase; color: var(--encre-douce); margin-bottom: .15rem; }
  .defaut { color: var(--encre-douce); }

  .tableau-enveloppe { overflow-x: auto; }
  table.compteurs { width: 100%; border-collapse: collapse; font-size: .9375rem; }
  table.compteurs caption { text-align: left; font-family: var(--mono); font-size: .7rem;
    letter-spacing: .1em; text-transform: uppercase; color: var(--encre-douce); padding-bottom: .5rem; }
  table.compteurs th[scope="col"] { text-align: right; font-size: .75rem; letter-spacing: .06em;
    text-transform: uppercase; color: var(--encre-douce); font-weight: 600; padding: .35rem .6rem; }
  table.compteurs th[scope="col"]:first-child { text-align: left; }
  table.compteurs th[scope="row"] { text-align: left; font-weight: 400; padding: .45rem .6rem .45rem 0; }
  table.compteurs td { text-align: right; padding: .45rem .6rem; font-family: var(--mono);
    font-variant-numeric: tabular-nums; font-size: .875rem; white-space: nowrap; }
  table.compteurs tbody tr { border-top: 1px solid var(--filet); }
  .num--avant { color: var(--avant); }
  .num--apres { color: var(--apres); font-weight: 600; }
  .num--eux   { color: var(--encre-douce); }

  .shots { display: grid; gap: 1rem; grid-template-columns: repeat(auto-fit, minmax(18rem, 1fr)); }
  .shot { margin: 0; display: flex; flex-direction: column; gap: .4rem; }
  .shot img { width: 100%; height: auto; display: block; border: 1px solid var(--filet); background: var(--panneau); }
  .shot figcaption { font-family: var(--mono); font-size: .72rem; letter-spacing: .04em; color: var(--encre-douce); }
  .shot--absente { border: 1px dashed var(--filet); padding: 2rem 1rem; text-align: center; color: var(--avant); }

  .preuve { margin: 0; max-width: 46rem; font-size: .9375rem; color: var(--encre-douce); }
  .reste h3 { font-family: var(--serif); font-size: 1.05rem; font-weight: 600; margin: 0 0 .4rem; }
  .reste ul { margin: 0; padding-left: 1.1rem; display: flex; flex-direction: column; gap: .4rem;
              max-width: 46rem; color: var(--encre-douce); font-size: .9375rem; }
  .reste { border-left: 3px solid var(--avant); padding-left: 1rem; }
  </style>

  <main class="page">
    <header class="tete">
      <h1>#{echapper(manifeste['titre'])}</h1>
      <p>#{echapper(manifeste['sous_titre'])}</p>
      <p class="horodatage">Reconstruit le #{Time.now.strftime('%d/%m/%Y à %H:%M')} · #{manifeste['etats'].size} état(s)</p>
    </header>

    <nav class="sommaire" aria-label="Les états">
      <ul>#{index}</ul>
    </nav>

    #{blocs.join("\n")}
  </main>
HTML

File.write(SORTIE, html)
warn "captures absentes : #{manquantes.join(', ')}" if manquantes.any?
puts "#{SORTIE} — #{(File.size(SORTIE) / 1024.0).round} Ko, #{manifeste['etats'].size} état(s)"
