# Capture et MESURE d'écrans réels, pour la boucle de parité visuelle.
#
# Pourquoi un script et pas un test système : un test système part de fixtures
# — deux lignes, un seul auteur, aucune longueur inégale. « Un état jugé sans
# données est un état non vérifié. » Ce script pilote le serveur de DÉV, qui
# porte le projet de démonstration peuplé.
#
# Il fait deux choses en un passage, au même viewport :
#   1. il MESURE (getComputedStyle / getBoundingClientRect) — des nombres, pas
#      un jugement à l'œil ;
#   2. il CAPTURE, en 1440×900 puis en 390×844.
#
# Il rend TROIS oracles de débordement, pas un : `scrollX`, `docScrollWidth` et
# surtout `innerWidth`. Le dernier est le seul fiable en étroit — voir le
# commentaire au point d'appel.
#
# Usage :
#   bundle exec ruby script/visual_capture.rb <slug>:<chemin> [<slug>:<chemin>…]
#   VP=desktop bundle exec ruby script/visual_capture.rb chat:/campfires/56
#
# Sorties : tmp/visual/<slug>-<viewport>.png  et  tmp/visual/<slug>.json
require "selenium-webdriver"
require "json"
require "fileutils"
require "base64"

BASE     = ENV.fetch("BASE", "http://localhost:3201")

# GARDE-FOU, posé le 2026-08-03 après s'être fait prendre.
#
# Le port 3201 sert le worktree PRINCIPAL. Lancé depuis le worktree d'un agent,
# ce script capture donc le code de quelqu'un d'autre — et rend des captures
# « OK » qui ne prouvent rien du travail en cours. Le défaut est silencieux :
# rien à l'écran ne dit quel arbre a produit la page.
#
# Depuis un worktree, on démarre son PROPRE serveur et on le nomme :
#   bin/rails s -p 3210 &   puis   BASE=http://localhost:3210 …
if __dir__.include?(".claude/worktrees") && !ENV.key?("BASE")
  abort <<~ERREUR
    ✋ Ce script tourne depuis un worktree d'agent, mais BASE n'est pas défini :
       il capturerait #{BASE}, qui sert le worktree PRINCIPAL — pas celui-ci.
       Démarre ton serveur (`bin/rails s -p 3210`) et relance avec
       BASE=http://localhost:3210.
  ERREUR
end
# ⚠️ CE SCRIPT NE SAIT PAS PHOTOGRAPHIER MY SEMISTO.
#
# Il ouvre une session UTILISATEUR (`/session/new`). Le portail membre a un
# sujet et un cookie PROPRES : toute URL `/my/…` y répond par une redirection
# vers `/my/login`. Le script capturait donc l'écran de connexion en croyant
# tenir la page demandée — et ses oracles décrivaient CE décor-là (2026-08-11).
#
# Pour un écran du portail : Selenium en un coup, avec un lien de connexion
# membre — `bin/rails runner 'print MySemisto::Token.login_link(Member.find(N))'`
# puis `GET /my/auth/verify?token=…`.
EMAIL    = ENV.fetch("EMAIL", "m.brasseur@exemple.org")
PASSWORD = ENV.fetch("PASSWORD", "password")
OUT      = File.expand_path("../tmp/visual", __dir__)

DESKTOP = [ 1440, 900 ].freeze
MOBILE  = [ 390, 844 ].freeze

# Chrome SYSTÈME, pas le Chrome épinglé des tests système. Le binaire épinglé
# (Chrome for Testing 149) ne rend plus une seule capture sur cette machine
# depuis macOS 25.3 : `save_screenshot` comme `Page.captureScreenshot` par CDP
# expirent en « Timed out receiving message from renderer », y compris sur un
# `data:text/html,<h1>hello</h1>`. Vérifié en isolant le navigateur du serveur.
# Le pin protège les tests système de la perte de FRAPPES et de CLICS en
# headless ; ce script ne tape ni ne clique — il navigue, mesure et capture.

# Le relevé. Un seul aller-retour JS par écran : l'inspecteur de sécurité coupe
# les évaluations qui ramassent des masses d'attributs, et un `getComputedStyle`
# par appel coûterait une minute par écran.
MEASURE = <<~JS
  const px = v => Math.round(parseFloat(v) * 10) / 10;
  const box = el => { if (!el) return null; const r = el.getBoundingClientRect();
    return { x: px(r.x), y: px(r.y), w: px(r.width), h: px(r.height) }; };
  const one = (el, props) => { if (!el) return null; const cs = getComputedStyle(el);
    const out = box(el); props.forEach(p => out[p] = cs[p]); return out; };

  const bar   = document.querySelector('[data-testid=perma-toolbar]');
  const panel = document.querySelector('[data-panel]') || document.querySelector('main > div.shadow-panel');
  const main  = document.querySelector('main');
  const head  = document.querySelector('body > header');

  return JSON.stringify({
    viewport: { w: innerWidth, h: innerHeight, dpr: devicePixelRatio },
    // Oracle de débordement latéral : on pousse à 200 px et on regarde si la
    // page a bougé. On REMET la position verticale d'origine — sinon la mesure
    // annule le défilement demandé et la capture suivante montre le haut de la
    // page en croyant montrer l'état défilé.
    scrollX_after_scroll: (() => { const y = scrollY; scrollTo(200, y); const x = scrollX; scrollTo(0, y); return x; })(),
    docScrollWidth: document.documentElement.scrollWidth,
    header: one(head, ['position', 'top', 'height', 'zIndex', 'backgroundColor']),
    bar: one(bar, ['position', 'top', 'zIndex', 'backgroundColor', 'boxShadow', 'borderBottomWidth', 'margin', 'padding', 'height']),
    barParentTag: bar ? bar.parentElement.tagName + '.' + bar.parentElement.className.slice(0, 60) : null,
    barInsidePanel: !!(bar && panel && panel.contains(bar)),
    panel: one(panel, ['backgroundColor', 'paddingTop', 'paddingLeft', 'paddingBottom', 'borderTopWidth', 'borderTopColor']),
    main: one(main, ['paddingTop', 'paddingLeft', 'paddingBottom', 'maxWidth']),
    h1: (() => { const h = document.querySelector('h1');
      return h ? { text: h.textContent.trim().slice(0, 40), ...one(h, ['fontSize', 'lineHeight', 'fontWeight', 'fontFamily']) } : null; })(),

    // §14 — l'état vide, confronté au relevé in situ de leur `.blank-slate` :
    // 480×155, 2px dashed, radius 8, padding 16, fond BLANC, flex ROW,
    // align-items center, gap 8, text-align START, svg de 24 px.
    // On mesure le PREMIER de l'écran, plus le compte : deux blocs au même
    // écran doivent porter le même dessin, c'est tout l'objet du registre.
    empty: (() => {
      const tous = document.querySelectorAll('[data-testid=empty-state], [data-testid=chat-empty], [data-testid=vault-apercu-empty]');
      const e = tous[0];
      if (!e) return null;
      const svg = e.querySelector('svg');
      return {
        n: tous.length,
        ...one(e, ['display', 'flexDirection', 'alignItems', 'gap', 'borderWidth', 'borderStyle',
                   'borderColor', 'borderRadius', 'padding', 'backgroundColor', 'textAlign', 'maxWidth']),
        contenu: one(e.querySelector('div'), ['fontSize', 'fontWeight', 'lineHeight']),
        icone: svg ? box(svg) : null,
        // Le registre ne vaut que s'il est UNIQUE : une seule chaîne de classes
        // pour tous les blocs de l'écran.
        dessins: [...new Set([...tous].map(x => x.className))].length
      };
    })(),

    // PORTE C — le compte des traitements.
    //
    // Pour chaque grappe de contrôles PAIRS (un élément qui porte au moins deux
    // contrôles enfants directs), on compte les contrôles et le nombre de
    // TRAITEMENTS visuels distincts qu'ils portent. Deux boutons voisins qui
    // font la même chose au même niveau doivent se ressembler ; c'est le
    // désaccord entre eux qui se lit « pas fini ». Le composer du chat est
    // passé de 5 contrôles / 3 traitements à 4 / 1 par cette mesure.
    //
    // `part_du_plus_large` : la part de la largeur de la grappe prise par son
    // plus large enfant — l'objet principal, quand il y en a un.
    grappes: (() => {
      const estControle = e => e.matches('button, a, input:not([type=hidden]), select, textarea, summary, [role=button]');
      const signature = e => { const c = getComputedStyle(e);
        return [c.backgroundColor, c.borderWidth, c.borderColor, c.borderRadius,
                c.boxShadow.slice(0, 30), c.fontWeight, c.padding].join('|'); };
      const out = [];
      document.querySelectorAll('main *').forEach(p => {
        const enfants = [...p.children].filter(e => estControle(e) && e.getBoundingClientRect().width > 0);
        if (enfants.length < 2) return;
        const largeur = p.getBoundingClientRect().width || 1;
        const plusLarge = Math.max(...[...p.children].map(e => e.getBoundingClientRect().width));
        out.push({
          ou: (p.dataset.testid ? '[' + p.dataset.testid + ']' : p.tagName.toLowerCase() + '.' + String(p.className).split(' ').slice(0, 3).join('.')).slice(0, 70),
          controles: enfants.length,
          traitements: new Set(enfants.map(signature)).size,
          part_du_plus_large: Math.round(plusLarge / largeur * 100)
        });
      });
      // Les grappes les plus disparates d'abord : c'est là que se joue le verdict.
      return out.sort((a, b) => (b.traitements - a.traitements) || (b.controles - a.controles)).slice(0, 8);
    })()
  });
JS

def driver(size)
  opts = Selenium::WebDriver::Chrome::Options.new
  opts.add_argument("--headless=new")
  opts.add_argument("--force-prefers-reduced-motion")
  opts.add_argument("--hide-scrollbars")
  opts.add_argument("--window-size=#{size[0]},#{size[1]}")
  d = Selenium::WebDriver.for(:chrome, options: opts)
  d.manage.timeouts.implicit_wait = 3
  d
end

def sign_in(d)
  d.navigate.to("#{BASE}/session/new")
  d.execute_script(<<~JS, EMAIL, PASSWORD)
    const p = document.querySelector('input[name=password]');
    p.form.querySelector('[name=email_address]').value = arguments[0];
    p.value = arguments[1];
    p.form.requestSubmit ? p.form.requestSubmit() : p.form.submit();
  JS
  sleep 1.5
end

# macOS impose une largeur MINIMALE de fenêtre autour de 500 px : demander
# 390 px rend une fenêtre de 500 px, et la capture suivante ment sur le mobile
# sans rien signaler. On passe donc par `Emulation.setDeviceMetricsOverride`,
# qui découple le viewport de la fenêtre — puis on VÉRIFIE `innerWidth`.
def fit_viewport!(d, size)
  d.manage.window.resize_to(size[0], size[1]) rescue nil
  if d.execute_script("return innerWidth") != size[0]
    d.execute_cdp("Emulation.setDeviceMetricsOverride",
      "width" => size[0], "height" => size[1], "deviceScaleFactor" => 1,
      "mobile" => size[0] < 500)
  end
  d.execute_script("return innerWidth")
end

# `save_screenshot` attend que le renderer soit stable et rend « Timed out
# receiving message from renderer » sur une page parfaitement valide dès qu'une
# animation tourne en boucle. On passe par CDP, qui capture l'état courant sans
# attendre cette stabilité — et on retombe sur la voie normale si CDP manque.
def shoot(d, path)
  data = d.execute_cdp("Page.captureScreenshot", "format" => "png", "captureBeyondViewport" => false)
  File.binwrite(path, Base64.decode64(data["data"]))
rescue StandardError => e
  warn "   CDP indisponible (#{e.class}) — repli sur save_screenshot"
  d.save_screenshot(path)
end

screens = ARGV.map { |a| a.split(":", 2) }
abort "usage: bundle exec ruby script/visual_capture.rb <slug>:<chemin> …" if screens.empty?

wanted = case ENV["VP"]
when "desktop" then [ [ :desktop, DESKTOP ] ]
when "mobile"  then [ [ :mobile, MOBILE ] ]
else [ [ :desktop, DESKTOP ], [ :mobile, MOBILE ] ]
end

FileUtils.mkdir_p(OUT)
report = {}

wanted.each do |label, size|
  d = driver(size)
  begin
    sign_in(d)
    real = fit_viewport!(d, size)
    warn "!! viewport #{label} demandé #{size[0]} px, obtenu #{real} px" if real != size[0]
    screens.each do |slug, path|
      d.navigate.to("#{BASE}#{path}")
      sleep 1.2

      # GARDE DE SESSION — sans elle, ce script ment en silence.
      #
      # Une seconde connexion au MÊME compte invalide la session de la
      # première : deux passes lancées en parallèle pour gagner du temps, et
      # toutes les navigations de la plus ancienne atterrissent sur
      # `/session/new`. Elles se photographient sans un mot, au même poids —
      # c'est le seul indice, et il n'apparaît qu'en comparant les fichiers.
      # Arrivé le 2026-08-14 : treize captures du login livrées à Michael
      # comme des écrans de Conceptio. Il l'a vu, la sonde non.
      #
      # On se reconnecte une fois — l'invalidation est bénigne et rejouable —
      # puis on renonce BRUYAMMENT plutôt que de rendre une capture fausse.
      if d.current_url.include?("/session/new") && !path.include?("/session/new")
        warn "   #{slug} : session perdue, reconnexion"
        sign_in(d)
        d.navigate.to("#{BASE}#{path}")
        sleep 1.2
        if d.current_url.include?("/session/new")
          abort "ABANDON : #{slug} rend l'écran de connexion même après reconnexion (#{d.current_url})"
        end
      end

      # SCROLL=400 : capturer l'état DÉFILÉ, seul endroit où l'on voit si le
      # contenu passe bien SOUS la barre au lieu de la traverser.
      if ENV["SCROLL"]
        d.execute_script("scrollTo(0, #{ENV['SCROLL'].to_i})")
        sleep 0.4
      end
      # OPEN='[data-testid=campfire-line-menu]' : déplie les `<details>` visés
      # AVANT de mesurer. Un menu ne se découvre qu'au survol au-dessus de `sm`,
      # et le survol ne se capture pas — sans ce cran, tout écran dont l'objet
      # est un menu se photographiait fermé, c'est-à-dire vide.
      if ENV["OPEN"]
        d.execute_script("document.querySelectorAll(arguments[0]).forEach(e => e.open = true)", ENV["OPEN"])
        sleep 0.4
      end
      # CLICK='[data-testid=vault-select-box]' : clique les éléments visés —
      # même besoin qu'OPEN, pour les états qui ne naissent que d'un geste
      # (une barre d'actions qui n'apparaît qu'avec une sélection cochée).
      # Un vrai clic, pas un état simulé : le contrôleur Stimulus est traversé.
      if ENV["CLICK"]
        d.execute_script("document.querySelectorAll(arguments[0]).forEach(e => e.click())", ENV["CLICK"])
        sleep 0.4
      end
      measured = JSON.parse(d.execute_script(MEASURE))
      (report[slug] ||= {})[label] = measured

      # TROIS oracles, et non un seul. `scrollX` ne suffit PAS : quand le
      # contenu déborde à 390 px, Chrome ÉLARGIT le viewport (390 → 404, voire
      # 722 sur une barre d'actions chargée) au lieu de laisser la page défiler
      # — et `scrollX` reste donc à 0 sur une mise en page cassée. C'est
      # `innerWidth` qui trahit. Relevé le 2026-08-03 en montant la barre
      # permanente des lentilles ; trois mesures s'y étaient laissé prendre.
      #
      # Corollaire, appris au même endroit : borner en `vw` AGGRAVE le défaut,
      # puisque le viewport élargi élargit le `vw`. On borne en `rem`.
      largeur = measured.dig("viewport", "w")
      doc     = measured["docScrollWidth"]
      alarmes = []
      alarmes << "viewport ÉLARGI à #{largeur} px (demandé #{size[0]})" if largeur != size[0]
      alarmes << "document plus large que le viewport (#{doc} > #{largeur})" if doc.to_i > largeur.to_i
      alarmes << "défilement latéral #{measured['scrollX_after_scroll']}" if measured["scrollX_after_scroll"].to_i > 0
      etat = alarmes.empty? ? "OK" : "⚠️  " + alarmes.join(" · ")
      puts "#{slug} #{label}: #{largeur}px — #{etat}"
      (report[slug] ||= {}).dig(label)&.store("alarmes", alarmes)
      shoot(d, File.join(OUT, "#{slug}-#{label}.png"))
    end
  ensure
    d.quit
  end
end

report.each { |slug, data| File.write(File.join(OUT, "#{slug}.json"), JSON.pretty_generate(data)) }
puts "→ #{OUT}"
