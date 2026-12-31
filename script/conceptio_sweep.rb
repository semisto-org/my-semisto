# Sonde d'intégration de Conceptio — la passe du designer, mesurée.
#
# Pourquoi ce script en plus de `visual_capture.rb` : celui-là mesure la PARITÉ
# visuelle (un registre de valeurs calculées, écran par écran). Celui-ci cherche
# des DÉFAUTS, sur tous les écrans de l'outil d'un coup, avec quatre oracles qui
# ne demandent aucun jugement à l'œil :
#
#   1. TEXTE COUPÉ   — `scrollWidth > clientWidth` sur tout ce qui porte du
#                      texte (champ, cellule, bouton, étiquette). Un nom latin
#                      tronqué sans ellipse est invisible à la lecture d'une
#                      capture : il faut le mesurer. Et le même test EN HAUTEUR
#                      pour ce qui enroule son texte en cachant le débordement
#                      (un `textarea` qui grandit mal coupe sa dernière ligne
#                      au lieu de sa fin de ligne — même défaut, autre axe).
#   2. CHEVAUCHEMENT — les panneaux flottants de l'éditeur (position fixed ou
#                      absolute, z>=10) confrontés deux à deux. C'est le défaut
#                      qui revient à chaque tranche : un panneau neuf posé sur
#                      la même bande basse qu'un ancien.
#   3. DÉBORDEMENT   — `scrollX` après un `scrollTo(200, y)`, le seul oracle
#                      fiable en 390 (cf. l'entête de `visual_capture.rb`).
#   4. CIBLES        — en 390, toute commande cliquable sous 44 px.
#
# Plus la console : une erreur JS sur un écran de l'éditeur = un geste mort.
#
# Usage :
#   bundle exec ruby script/conceptio_sweep.rb              # tous les écrans
#   BASE=http://localhost:3210 VP=mobile bundle exec ruby script/conceptio_sweep.rb
#   DESIGN=3 bundle exec ruby script/conceptio_sweep.rb
#
# Sortie : tmp/visual/conceptio-sweep.json + un résumé lisible sur stderr.
require "selenium-webdriver"
require "json"
require "fileutils"

BASE     = ENV.fetch("BASE", "http://localhost:3210")
EMAIL    = ENV.fetch("EMAIL", "m.brasseur@exemple.org")
PASSWORD = ENV.fetch("PASSWORD", "password")
DESIGN   = ENV.fetch("DESIGN", "3")
OUT      = File.expand_path("../tmp/visual", __dir__)

DESKTOP = [ 1440, 900 ].freeze
MOBILE  = [ 390, 844 ].freeze

SCREENS = {
  "index"        => "/conceptio/designs",
  "fiche"        => "/conceptio/designs/#{DESIGN}",
  "editeur"      => "/conceptio/designs/#{DESIGN}/conception",
  "patches"      => "/conceptio/designs/#{DESIGN}/conception?tab=patches",
  "palette"      => "/conceptio/designs/#{DESIGN}/conception?tab=palette",
  "palette-appro" => "/conceptio/designs/#{DESIGN}/conception?tab=palette&view=supply",
  "palette-qte"  => "/conceptio/designs/#{DESIGN}/conception?tab=palette&view=quantities",
  "palette-chantier" => "/conceptio/designs/#{DESIGN}/conception?tab=palette&view=worksite",
  "palette-entretien" => "/conceptio/designs/#{DESIGN}/conception?tab=palette&view=maintenance",
  "temporel"     => "/conceptio/designs/#{DESIGN}/conception?tab=temporal",
  "analyse"      => "/conceptio/designs/#{DESIGN}/analysis",
  "analyse-methodo" => "/conceptio/designs/#{DESIGN}/analysis?tab=methodology",
  "analyse-entretien" => "/conceptio/designs/#{DESIGN}/analysis?tab=interview",
  "analyse-notes" => "/conceptio/designs/#{DESIGN}/analysis?tab=observations",
  "analyse-sol"  => "/conceptio/designs/#{DESIGN}/analysis?tab=soil",
  "devis"        => "/conceptio/designs/#{DESIGN}/quotes",
  "devis-neuf"   => "/conceptio/designs/#{DESIGN}/quotes/new",
  "chantier"     => "/conceptio/designs/#{DESIGN}/worksite_photos",
  "suivi"        => "/conceptio/designs/#{DESIGN}/follow_up",
  # F5 — les réglages de la lentille : un écran de plus à tenir sous la sonde.
  "reglages"     => "/conceptio/settings"
}.freeze

# Un seul aller-retour JS par écran : l'inspecteur de sécurité coupe les
# évaluations qui ramassent des masses d'attributs.
PROBE = <<~JS
  // « Visible » au sens de l'œil, pas du DOM. Un popover fermé garde sa boîte :
  // sans le test de POINT (le pixel du centre appartient-il bien à l'élément ?),
  // la sonde rapporte des chevauchements que personne ne voit — et le vrai
  // défaut se noie dans le bruit.
  const visible = el => {
    if (el.checkVisibility && !el.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true })) return false;
    const r = el.getBoundingClientRect();
    if (r.width < 1 || r.height < 1) return false;
    if (r.bottom < 0 || r.top > innerHeight || r.right < 0 || r.left > innerWidth) return false;
    const cx = Math.min(Math.max(r.left + r.width / 2, 1), innerWidth - 1);
    const cy = Math.min(Math.max(r.top + r.height / 2, 1), innerHeight - 1);
    const hit = document.elementFromPoint(cx, cy);
    return !!hit && (hit === el || el.contains(hit) || hit.contains(el));
  };
  const label = el => {
    const t = (el.value || el.textContent || el.getAttribute('placeholder') || '').trim().replace(/\\s+/g, ' ');
    return t.slice(0, 60);
  };
  const path = el => {
    const bits = [];
    for (let e = el; e && e.tagName && bits.length < 3; e = e.parentElement) {
      const id = e.getAttribute('data-testid');
      bits.unshift(id ? `[${id}]` : e.tagName.toLowerCase());
      if (id) break;
    }
    return bits.join('>');
  };

  // 1. TEXTE COUPÉ. On exclut ce qui défile PAR DESSEIN (overflow-auto/scroll)
  //    et les conteneurs de mise en page : seul le texte qui se donne pour
  //    lisible compte.
  const clipped = [];
  document.querySelectorAll('input, textarea, button, td, th, label, span, a, dd, dt, h1, h2, h3, option, summary').forEach(el => {
    if (!visible(el)) return;
    const cs = getComputedStyle(el);
    if (cs.overflowX === 'auto' || cs.overflowX === 'scroll') return;
    if (cs.textOverflow === 'ellipsis') return;  // coupe assumée, et signalée à l'œil
    if (el.scrollWidth > el.clientWidth + 1 && el.clientWidth > 0) {
      clipped.push({ el: path(el), tag: el.tagName.toLowerCase(), texte: label(el),
                     client: el.clientWidth, scroll: el.scrollWidth });
    }
    // Un champ qui ENROULE son texte ne coupe plus en largeur — il coupe en
    // HAUTEUR si sa boîte n'a pas suivi. Sans cet axe, remplacer un `input` par
    // un `textarea` fait simplement disparaître le défaut du rapport.
    if ((cs.overflowY === 'hidden' || cs.overflowY === 'clip') &&
        el.scrollHeight > el.clientHeight + 1 && el.clientHeight > 0) {
      clipped.push({ el: path(el), tag: el.tagName.toLowerCase(), texte: label(el), axe: 'hauteur',
                     client: el.clientHeight, scroll: el.scrollHeight });
    }
  });

  // 2. CHEVAUCHEMENT des panneaux flottants.
  const flottants = [...document.querySelectorAll('*')].filter(el => {
    if (!visible(el)) return false;
    const cs = getComputedStyle(el);
    if (cs.position !== 'absolute' && cs.position !== 'fixed') return false;
    return (parseInt(cs.zIndex, 10) || 0) >= 10;
  });
  const chevauche = [];
  for (let i = 0; i < flottants.length; i++) {
    for (let j = i + 1; j < flottants.length; j++) {
      const a = flottants[i], b = flottants[j];
      if (a.contains(b) || b.contains(a)) continue;
      const ra = a.getBoundingClientRect(), rb = b.getBoundingClientRect();
      const ox = Math.min(ra.right, rb.right) - Math.max(ra.left, rb.left);
      const oy = Math.min(ra.bottom, rb.bottom) - Math.max(ra.top, rb.top);
      if (ox > 2 && oy > 2) {
        chevauche.push({ a: path(a), b: path(b), ta: label(a), tb: label(b),
                         ox: Math.round(ox), oy: Math.round(oy) });
      }
    }
  }

  // 4. CIBLES trop petites (mobile seulement, filtré à l'appel).
  const petites = [];
  document.querySelectorAll('button, a, [role=button], input[type=submit], summary').forEach(el => {
    if (!visible(el)) return;
    const r = el.getBoundingClientRect();
    if (r.height < 44 || r.width < 24) {
      petites.push({ el: path(el), texte: label(el), w: Math.round(r.width), h: Math.round(r.height) });
    }
  });

  return JSON.stringify({
    titre: document.title,
    coupes: clipped.slice(0, 40),
    chevauchements: chevauche.slice(0, 20),
    cibles: petites.slice(0, 40),
    scrollX: (() => { const y = scrollY; scrollTo(200, y); const x = scrollX; scrollTo(0, y); return x; })(),
    docScrollWidth: document.documentElement.scrollWidth,
    innerWidth: innerWidth
  });
JS

def driver(size)
  opts = Selenium::WebDriver::Chrome::Options.new
  opts.add_argument("--headless=new")
  opts.add_argument("--force-prefers-reduced-motion")
  opts.add_argument("--hide-scrollbars")
  opts.add_argument("--window-size=#{size[0]},#{size[1]}")
  opts.add_option("goog:loggingPrefs", { browser: "ALL" })
  d = Selenium::WebDriver.for(:chrome, options: opts)
  d.manage.timeouts.implicit_wait = 2
  d
end

def sign_in(d)
  d.navigate.to("#{BASE}/session/new")
  d.execute_script(<<~JS, EMAIL, PASSWORD)
    const p = document.querySelector('input[name=password]');
    p.form.querySelector('[name=email_address]').value = arguments[0];
    p.value = arguments[1];
    p.form.requestSubmit();
  JS
  sleep 1.5
end

def fit_viewport!(d, size)
  d.manage.window.resize_to(size[0], size[1]) rescue nil
  if d.execute_script("return innerWidth") != size[0]
    d.execute_cdp("Emulation.setDeviceMetricsOverride",
      "width" => size[0], "height" => size[1], "deviceScaleFactor" => 1,
      "mobile" => size[0] < 500)
  end
  d.execute_script("return innerWidth")
end

wanted = case ENV["VP"]
when "desktop" then [ [ :desktop, DESKTOP ] ]
when "mobile"  then [ [ :mobile, MOBILE ] ]
else [ [ :desktop, DESKTOP ], [ :mobile, MOBILE ] ]
end
only = ENV["ONLY"]&.split(",")

FileUtils.mkdir_p(OUT)
report = {}

wanted.each do |label, size|
  d = driver(size)
  begin
    sign_in(d)
    actual = fit_viewport!(d, size)
    warn "!! viewport #{label} demandé #{size[0]} px, obtenu #{actual} px" if actual != size[0]

    SCREENS.each do |slug, path|
      next if only && !only.include?(slug)
      d.navigate.to("#{BASE}#{path}")
      sleep 1.2
      measure = JSON.parse(d.execute_script(PROBE))
      errors = begin
        d.logs.get(:browser).select { |l| l.level == "SEVERE" }.map { |l| l.message.to_s[0, 200] }
      rescue StandardError
        []
      end
      measure["console"] = errors
      # Les cibles ne se jugent qu'en mobile : au-dessus, la souris n'a pas
      # besoin de 44 px.
      measure.delete("targets") unless label == :mobile
      report["#{slug}-#{label}"] = measure
    end
  ensure
    d.quit
  end
end

File.write("#{OUT}/conceptio-sweep.json", JSON.pretty_generate(report))

# Résumé lisible : seulement ce qui cloche.
total = 0
report.each do |key, m|
  worries = []
  worries << "débordement scrollX=#{m['scrollX']}" if m["scrollX"].to_i > 0
  worries << "#{m['coupes'].size} texte(s) coupé(s)" if m["coupes"].any?
  worries << "#{m['chevauchements'].size} chevauchement(s)" if m["chevauchements"].any?
  worries << "#{m['targets'].size} cible(s) < 44 px" if m["targets"]&.any?
  worries << "#{m['console'].size} erreur(s) console" if m["console"].any?
  next if worries.empty?
  total += 1
  warn "\n■ #{key} — #{worries.join(' · ')}"
  m["coupes"].to_a.first(6).each { |c| warn "    coupé  #{c['tag']} #{c['el']} « #{c['texte']} » #{c['axe'] || 'largeur'} #{c['client']}→#{c['scroll']}" }
  m["chevauchements"].to_a.first(4).each { |c| warn "    chevauche #{c['a']} « #{c['ta']} » × #{c['b']} « #{c['tb']} » (#{c['ox']}×#{c['oy']} px)" }
  m["targets"].to_a.first(6).each { |c| warn "    cible  #{c['el']} « #{c['texte']} » #{c['w']}×#{c['h']}" }
  m["console"].to_a.first(3).each { |c| warn "    console #{c}" }
end
warn "\n#{total} écran(s) avec au moins un souci · rapport complet : #{OUT}/conceptio-sweep.json"
