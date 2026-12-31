# Construit `docs/gate-visuel-conceptio.html` — la planche de revue du gate visuel.
#
# Pourquoi cette page existe : quarante critères de Conceptio sont construits,
# testés et déployés, et aucun n'est coché. La règle 7 de SEQUENCING dit qu'une
# feature n'est `[x]` qu'après le jugement de Michael. Ce jugement coûtait
# jusqu'ici une session de clics écran par écran ; il coûte désormais une page.
#
# La page est AUTONOME (captures inlinées en JPEG réduits) et ne rend QUE le
# corps : elle est publiée en Artifact, qui fournit l'enveloppe HTML.
#
#   bundle exec ruby script/gate_visuel_page.rb
require "json"
require "base64"
require "fileutils"

ROOT      = File.expand_path("..", __dir__)
MANIFESTE = File.join(ROOT, "docs", "gate-visuel-conceptio.json")
ISA       = File.join(ROOT, "ISA.md")
CAPTURES  = File.join(ROOT, "tmp", "visual")
CACHE     = File.join(ROOT, "tmp", "gate-visuel-vignettes")
SORTIE    = File.join(ROOT, "docs", "gate-visuel-conceptio.html")

FileUtils.mkdir_p(CACHE)

# 1100 px : assez pour lire une composition et juger une densité, pas pour
# compter les pixels. Le jugement porte sur la composition, pas sur le rendu.
LARGEUR = 1100

def echappe(text)
  text.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub('"', "&quot;")
end

# Les captures pèsent lourd en PNG. `sips` est natif macOS : pas de dépendance.
def vignette(slug, viewport)
  source = File.join(CAPTURES, "#{slug}-#{viewport}.png")
  return nil unless File.exist?(source)

  target = File.join(CACHE, "#{slug}-#{viewport}.jpg")
  if !File.exist?(target) || File.mtime(source) > File.mtime(target)
    ok = system("sips", "-s", "format", "jpeg", "-s", "formatOptions", "70",
                "-Z", LARGEUR.to_s, source, "--out", target,
                out: File::NULL, err: File::NULL)
    return nil unless ok
  end
  "data:image/jpeg;base64,#{Base64.strict_encode64(File.binread(target))}"
end

# Le texte du critère vient de l'ISA, source de vérité — jamais recopié à la
# main, sinon la planche et le registre divergent au premier amendement.
def criteres_de_lisa
  table = {}
  File.readlines(ISA, chomp: true).each do |row|
    next unless row =~ /^- \[([x~ ])\] (ISC-[0-9.]+): (.+)$/
    state, id, remainder = $1, $2, $3

    # Le titre est en gras s'il y en a un ; sinon la première phrase fait office.
    title = remainder[/\A\*\*(.+?)\*\*/, 1] || remainder.split(/[—.] /).first.to_s
    body = remainder.sub(/\A\*\*.+?\*\*\s*[—-]?\s*/, "")
    # On coupe à la preuve : ce qui suit « ✓ » est le journal de livraison,
    # pas la promesse. Michael juge la promesse contre l'écran.
    # Une ligne d'ISA porte la PROMESSE, puis le JOURNAL de sa livraison. Le
    # journal s'annonce par un marqueur en gras — « **✓ 2026-08-10** » ou
    # « **[~] T5 (acecfb8)** » selon la vague. Michael juge la promesse contre
    # l'écran ; le journal, il l'a déjà lu dans SEQUENCING.
    promise = body.split(/\*\*\s*(?:✓|\[[x~ ]\])|\*\(/).first.to_s.strip
    promise = promise.sub(/\s*(?:Probe|Probes)\s*:.*\z/m, "").strip
    promise = promise[0, 420].sub(/\s+\S*\z/, "") + "…" if promise.length > 420

    table[id] = {
      etat: state,
      titre: title.gsub(/[*`]/, ""),
      promesse: promise.gsub(/\*\*/, "").gsub(/`/, "").strip
    }
  end
  table
end

manifest = JSON.parse(File.read(MANIFESTE))
criteria  = criteres_de_lisa

# SECOND FILET. Le générateur ne sait pas à quoi un écran DEVRAIT ressembler,
# mais il sait reconnaître le même écran rendu plusieurs fois : des captures
# d'écrans différents qui pèsent exactement le même nombre d'octets sont la
# même image. C'est la signature du 2026-08-14 — treize captures de l'écran de
# connexion à 29 Ko pile, publiées comme des écrans de Conceptio. La garde de
# session vit dans `visual_capture.rb` ; celle-ci attrape les autres chemins
# par lesquels une page unique peut se retrouver partout.
def refuse_les_captures_jumelles!
  %w[desktop mobile].each do |viewport|
    sizes = Hash.new { |h, k| h[k] = [] }
    Dir[File.join(CAPTURES, "cx-*-#{viewport}.png")].each do |f|
      sizes[File.size(f)] << File.basename(f)
    end
    twins = sizes.select { |_, files| files.size >= 3 }
    next if twins.empty?

    twins.each do |size, files|
      warn "!! #{files.size} captures #{viewport} pèsent #{size} octets À L'OCTET PRÈS :"
      files.sort.each { |f| warn "     #{f}" }
    end
    abort "ABANDON : des écrans différents rendent la même image. Recapture avant de publier."
  end
end

refuse_les_captures_jumelles!

blocks = []
missing = []
criteria_total = 0

manifest["ecrans"].each do |screen|
  desktop = vignette(screen["slug"], "desktop")
  mobile  = vignette(screen["slug"], "mobile")

  if desktop.nil? && mobile.nil?
    missing << screen
    next
  end

  list = screen["criteres"].map do |id|
    c = criteria[id]
    next unless c
    criteria_total += 1
    <<~HTML
      <li class="critere">
        <span class="cid">#{echappe(id)}</span>
        <div class="ctxt">
          <p class="ctitre">#{echappe(c[:titre])}</p>
          <p class="cpromesse">#{echappe(c[:promesse])}</p>
        </div>
      </li>
    HTML
  end.compact.join

  views = []
  views << %(<figure class="vue vue-desktop"><img src="#{desktop}" alt="#{echappe(screen['nom'])} en 1440 px" loading="lazy"><figcaption>1440 × 900</figcaption></figure>) if desktop
  views << %(<figure class="vue vue-mobile"><img src="#{mobile}" alt="#{echappe(screen['nom'])} en 390 px" loading="lazy"><figcaption>390 × 844</figcaption></figure>) if mobile

  blocks << <<~HTML
    <section class="ecran" id="#{echappe(screen['slug'])}">
      <header class="ecran-tete">
        <h2>#{echappe(screen['nom'])}</h2>
        <code>#{echappe(screen['chemin'])}</code>
      </header>
      #{list.empty? ? '' : %(<ul class="criteres">#{list}</ul>)}
      <div class="vues">#{views.join}</div>
    </section>
  HTML
end

outside = manifest["hors_ecran"].map do |h|
  c = criteria[h["critere"]]
  %(<li><span class="cid">#{echappe(h['critere'])}</span><div class="ctxt"><p class="ctitre">#{echappe(c ? c[:titre] : '')}</p><p class="cpromesse">#{echappe(h['note'])}</p></div></li>)
end.join

absent = missing.map { |e| %(<li><span class="cid">#{echappe(e['criteres'].join(' '))}</span><div class="ctxt"><p class="ctitre">#{echappe(e['nom'])}</p><p class="cpromesse">Pas de capture — #{echappe(e['chemin'])}</p></div></li>) }.join

html = <<~HTML
  <title>Gate visuel — Conceptio</title>
  <style>
  :root {
    --ground: #f7f5f2; --panel: #ffffff; --line: #dbd3c9;
    --ink: #262119; --ink-soft: #554c3f; --ink-faint: #6e6355;
    --plum: #5b5781; --plum-soft: #e8e6f0;
    --forest: #3d7d42; --amber: #b8851a; --rouge: #c03c28;
    --shadow: 0 1px 2px rgba(38,33,25,.06), 0 8px 24px -12px rgba(38,33,25,.18);
  }
  @media (prefers-color-scheme: dark) {
    :root {
      --ground: #12100c; --panel: #1b1712; --line: #332d25;
      --ink: #ede9e3; --ink-soft: #dbd3c9; --ink-faint: #9c9184;
      --plum: #9189b8; --plum-soft: #2b2940;
      --forest: #5a9a5e; --amber: #d9a527; --rouge: #e0705c;
      --shadow: 0 1px 2px rgba(0,0,0,.4), 0 8px 24px -12px rgba(0,0,0,.6);
    }
  }
  :root[data-theme="dark"] {
    --ground: #12100c; --panel: #1b1712; --line: #332d25;
    --ink: #ede9e3; --ink-soft: #dbd3c9; --ink-faint: #9c9184;
    --plum: #9189b8; --plum-soft: #2b2940;
    --forest: #5a9a5e; --amber: #d9a527; --rouge: #e0705c;
    --shadow: 0 1px 2px rgba(0,0,0,.4), 0 8px 24px -12px rgba(0,0,0,.6);
  }
  :root[data-theme="light"] {
    --ground: #f7f5f2; --panel: #ffffff; --line: #dbd3c9;
    --ink: #262119; --ink-soft: #554c3f; --ink-faint: #6e6355;
    --plum: #5b5781; --plum-soft: #e8e6f0;
    --forest: #3d7d42; --amber: #b8851a; --rouge: #c03c28;
    --shadow: 0 1px 2px rgba(38,33,25,.06), 0 8px 24px -12px rgba(38,33,25,.18);
  }

  body {
    background: var(--ground); color: var(--ink);
    font-family: "Instrument Sans", ui-sans-serif, system-ui, -apple-system, "Segoe UI", sans-serif;
    font-size: 0.9375rem; line-height: 1.6;
    margin: 0; padding: 0 1.25rem 6rem;
    -webkit-font-smoothing: antialiased;
  }
  .wrap { max-width: 1180px; margin: 0 auto; }

  .chapeau { padding: 4rem 0 2.5rem; border-bottom: 1px solid var(--line); }
  .eyebrow {
    font-size: 0.6875rem; font-weight: 600; text-transform: uppercase;
    letter-spacing: .14em; color: var(--plum); margin: 0 0 1rem;
  }
  h1 {
    font-family: "EB Garamond", "Cormorant Garamond", Georgia, serif;
    font-style: italic; font-weight: 600; letter-spacing: -0.02em;
    font-size: clamp(2.2rem, 5vw, 3.4rem); line-height: 1.05;
    margin: 0 0 1.25rem; text-wrap: balance; color: var(--ink);
  }
  .chapeau p { max-width: 62ch; color: var(--ink-soft); margin: 0 0 1rem; }
  .compteurs { display: flex; flex-wrap: wrap; gap: 2.5rem; margin-top: 2rem; }
  .compteur strong {
    display: block; font-family: "EB Garamond", Georgia, serif;
    font-size: 2.25rem; font-weight: 600; line-height: 1;
    font-variant-numeric: tabular-nums; color: var(--plum);
  }
  .compteur span {
    display: block; margin-top: .35rem; font-size: 0.6875rem; font-weight: 600;
    text-transform: uppercase; letter-spacing: .1em; color: var(--ink-faint);
  }

  .mode-emploi {
    margin: 2.5rem 0 0; padding: 1.25rem 1.5rem;
    background: var(--plum-soft); border-radius: 4px;
  }
  .mode-emploi p { margin: 0; max-width: 62ch; color: var(--ink-soft); }
  .mode-emploi b { color: var(--ink); }

  .ecran { padding: 3.5rem 0; border-bottom: 1px solid var(--line); }
  .ecran-tete { display: flex; flex-wrap: wrap; align-items: baseline; gap: .75rem 1.25rem; margin-bottom: 1.5rem; }
  .ecran-tete h2 {
    font-family: "EB Garamond", "Cormorant Garamond", Georgia, serif;
    font-style: italic; font-weight: 600; letter-spacing: -0.015em;
    font-size: 1.75rem; line-height: 1.15; margin: 0; color: var(--ink);
  }
  .ecran-tete code {
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-size: 0.75rem; color: var(--ink-faint);
    background: var(--panel); border: 1px solid var(--line);
    padding: .2rem .5rem; border-radius: 3px; word-break: break-all;
  }

  .criteres, .liste-plate { list-style: none; margin: 0 0 2rem; padding: 0; display: grid; gap: .875rem; }
  .critere, .liste-plate li { display: grid; grid-template-columns: 5.5rem 1fr; gap: 1rem; align-items: start; }
  .cid {
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-size: 0.75rem; font-weight: 600; font-variant-numeric: tabular-nums;
    color: var(--plum); padding-top: .15rem; letter-spacing: -.02em;
  }
  .ctitre { margin: 0; font-weight: 600; color: var(--ink); }
  .cpromesse { margin: .2rem 0 0; color: var(--ink-soft); font-size: 0.875rem; max-width: 78ch; }

  .vues { display: grid; grid-template-columns: 1fr; gap: 1.5rem; }
  @media (min-width: 900px) { .vues { grid-template-columns: 2.4fr 1fr; align-items: start; } }
  .vue { margin: 0; }
  .vue img {
    display: block; width: 100%; height: auto;
    border: 1px solid var(--line); border-radius: 4px;
    box-shadow: var(--shadow); background: var(--panel);
  }
  .vue figcaption {
    margin-top: .5rem; font-size: 0.6875rem; font-weight: 600;
    text-transform: uppercase; letter-spacing: .1em; color: var(--ink-faint);
  }

  .annexe { padding: 3.5rem 0 0; }
  .annexe h2 {
    font-family: "EB Garamond", Georgia, serif; font-style: italic;
    font-weight: 600; font-size: 1.5rem; margin: 0 0 1.25rem; color: var(--ink);
  }
  .annexe + .annexe { padding-top: 2.5rem; }

  a { color: var(--plum); }
  a:focus-visible, img:focus-visible { outline: 2px solid var(--plum); outline-offset: 3px; }
  @media (prefers-reduced-motion: reduce) { * { animation: none !important; transition: none !important; } }
  </style>

  <div class="wrap">
    <header class="chapeau">
      <p class="eyebrow">Terranova · règle 7 de SEQUENCING</p>
      <h1>#{echappe(manifest['titre'])}</h1>
      <p>#{echappe(manifest['sous_titre'])}</p>
      <div class="compteurs">
        <div class="compteur"><strong>#{criteria_total}</strong><span>critères montrés</span></div>
        <div class="compteur"><strong>#{blocks.size}</strong><span>écrans capturés</span></div>
        <div class="compteur"><strong>2</strong><span>formats par écran</span></div>
      </div>
      <div class="mode-emploi">
        <p><b>Comment juger.</b> Descends la page. Pour chaque critère, la question est : <b>l'écran tient-il la promesse écrite à côté&nbsp;?</b> Réponds-moi par numéro — « 488 oui, 495 non, 497 à revoir » suffit. Ce qui passe devient <code>[x]</code> dans l'ISA ; ce qui ne passe pas devient une ligne de défaut que je corrige.</p>
        <p style="margin-top:.75rem"><b>Les données sont réelles</b> — #{echappe(manifest['design'])}. Pas de fixtures&nbsp;: un état jugé sans données est un état non vérifié.</p>
      </div>
    </header>

    #{blocks.join}

    <section class="annexe">
      <h2>Ce qui ne se juge pas sur un écran</h2>
      <ul class="liste-plate">#{outside}</ul>
    </section>

    #{absent.empty? ? '' : %(<section class="annexe"><h2>Ce que je n'ai pas pu te montrer</h2><ul class="liste-plate">#{absent}</ul></section>)}
  </div>
HTML

File.write(SORTIE, html)
weight = (File.size(SORTIE) / 1024.0 / 1024.0).round(2)
warn "#{SORTIE} — #{blocks.size} écrans, #{criteria_total} critères, #{weight} Mo"
warn "MANQUANTS : #{missing.map { |m| m['slug'] }.join(', ')}" unless missing.empty?
