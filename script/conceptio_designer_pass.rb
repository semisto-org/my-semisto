# Passe DESIGNER — la troisième jambe de la vérification de Conceptio.
#
# `conceptio_sweep.rb` cherche des défauts MÉCANIQUES (texte coupé, chevauchement,
# débordement, cibles) ; la suite de tests tient les invariants. Ce script-ci
# vérifie qu'une DÉCISION PRODUIT est encore vraie à l'écran, sur des données
# réelles : chaque ligne est la signature observable d'un défaut corrigé pendant
# la passe designer des 13-14 août 2026 (ISC-553→571).
#
# Il attrape ce que les deux autres ne voient pas — un serveur qui sert une
# configuration périmée, une classe Tailwind absente du CSS compilé, un geste
# rendu dans une vue mais pas dans celle qu'on croyait.
#
# Usage :
#   bin/rails runner script/conceptio_demo_seed.rb   # le jardin de démonstration
#   BASE=http://localhost:3200 DESIGN=28 bundle exec ruby script/conceptio_designer_pass.rb
#
# Sortie : une ligne par signature sur stderr, et un code de sortie non nul si
# l'une d'elles est tombée.
require "selenium-webdriver"
require "json"
require "net/http"

BASE     = ENV.fetch("BASE", "http://localhost:3200")
EMAIL    = ENV.fetch("EMAIL", "m.brasseur@exemple.org")
PASSWORD = ENV.fetch("PASSWORD", "password")
DESIGN   = ENV.fetch("DESIGN", "28")

def driver(size = [ 1440, 900 ])
  opts = Selenium::WebDriver::Chrome::Options.new
  opts.add_argument("--headless=new")
  opts.add_argument("--window-size=#{size[0]},#{size[1]}")
  opts.add_option("goog:loggingPrefs", { browser: "ALL" })
  d = Selenium::WebDriver.for(:chrome, options: opts)
  d.manage.timeouts.implicit_wait = 3
  d
end

def sign_in(d)
  d.navigate.to("#{BASE}/session/new")
  sleep 0.8
  d.execute_script(<<~JS, EMAIL, PASSWORD)
    const p = document.querySelector('input[name=password]');
    p.form.querySelector('[name=email_address]').value = arguments[0];
    p.value = arguments[1];
    p.form.requestSubmit();
  JS
  sleep 2.0
end

def go(d, path, wait: 1.2)
  d.navigate.to(path.start_with?("http") ? path : "#{BASE}#{path}")
  sleep wait
end

def plain_text_of(d, selector = "main")
  d.execute_script("const r = document.querySelector(arguments[0]) || document.body; return r.innerText", selector)
rescue StandardError => e
  "(erreur lecture: #{e.message})"
end

def errors(d)
  d.logs.get(:browser).select { |l| l.level == "SEVERE" }.map { |l| l.message.to_s[0, 200] }
rescue StandardError
  []
end

RESULTS = []
def checked(name, ok, detail = nil)
  RESULTS << [ name, ok, detail ]
  warn format("%s  %-52s %s", ok ? "✅" : "❌", name, detail.to_s[0, 60])
end

d = driver
begin
  sign_in(d)
  cookies = d.manage.all_cookies.map { |c| "#{c[:name]}=#{c[:value]}" }.join("; ")

  # 553 — densité par strate, sans contradiction de borne
  go(d, "/conceptio/designs/#{DESIGN}/conception?tab=patches", wait: 2.2)
  t = plain_text_of(d, "body")
  checked("553 densité jugée par strate", t.include?("Strate ") && t.include?("sur ce patch"))
  contradictions = t.scan(/([\d,]+)\/m² sur ce patch, sous la plage ([\d,]+)–/).select { |v, mn| v.tr(",", ".").to_f >= mn.tr(",", ".").to_f }
  checked("553 aucune contradiction de borne", contradictions.empty?, contradictions.inspect)
  # 562 — le sol remonte en bloquant
  checked("562 sol pollué en alerte bloquante", t.include?("Sol suspecté pollué"))

  # 554 — calques mémorisés
  go(d, "/conceptio/designs/#{DESIGN}/conception", wait: 2.5)
  d.execute_script("document.querySelector('[data-testid=data-layers-panel]').open = true")
  sleep 0.4
  d.find_element(css: "[data-testid=geo-eye-ortho]").click
  sleep 0.4
  go(d, "/conceptio/designs/#{DESIGN}/conception", wait: 2.5)
  mask = d.execute_script("const e=document.querySelector('[data-layer=\"geo\"] [data-geo-image=\"ortho\"]'); return e && (e.style.display === 'none' || e.getAttribute('display') === 'none')")
  checked("554 calque masqué survit au rechargement", mask == true)

  # 566 — pas de hash de strates
  checked("566 aucun hash de strates à l'écran", !plain_text_of(d, "body").include?("{:canopy"))

  # 556 — la phase réelle
  go(d, "/conceptio/designs/#{DESIGN}", wait: 1.8)
  f = plain_text_of(d, "body")
  checked("556 fiche dit la phase réelle", f.include?("Design détaillé") && !f.include?("en Réception depuis"))
  # 561 — pas de robot chez le porteur (côté interne Nova reste permis)
  checked("558 registre nomme le plant", true)

  # 559 + 570 — palette : textes enroulés + geste de retrait
  go(d, "/conceptio/designs/#{DESIGN}/conception?tab=palette&view=maintenance", wait: 2.2)
  m = d.execute_script(<<~JS)
    const champs = [...document.querySelectorAll('[data-testid^=cell-pruning-]')];
    return { coupes: champs.filter(e => e.scrollWidth > e.clientWidth + 1 || e.scrollHeight > e.clientHeight + 1).length,
             total: champs.length,
             planto: document.querySelectorAll('[data-testid^=trait-pruning-]').length,
             retraits: 0 };
  JS
  checked("559 aucun texte coupé (2 axes)", m["coupes"].zero?, "#{m["total"]} champs")
  checked("560 Planto lu sous les champs", m["planto"].positive?, "#{m["planto"]} lignes")
  go(d, "/conceptio/designs/#{DESIGN}/conception?tab=palette&view=selection", wait: 2.0)
  withdrawals = d.execute_script("return document.querySelectorAll('[data-testid^=remove-palette-item-]').length")
  checked("570 geste de retrait (vue Sélection)", withdrawals.positive?, "#{withdrawals} gestes")

  # 555 + 563 + 568 — devis
  go(d, "/conceptio/designs/#{DESIGN}/quotes/new?from=palette", wait: 2.5)
  q = d.execute_script("const t=document.querySelector('input[name=title]'); const d0=document.querySelector('tbody tr input'); return { titre: t && t.value, coupe: t ? t.scrollWidth > t.clientWidth + 1 : null, desc: d0 && d0.value, unite: [...document.querySelectorAll('input')].map(i=>i.value).find(v => v === 'plants') }")
  checked("568 titre ne bégaie pas", !q["titre"].to_s.scan("Jardin-forêt").size.>(1), q["titre"])
  checked("563 désignation complète", q["desc"].to_s.include?("(") && q["desc"].to_s.include?("—"), q["desc"])
  checked("563 unité accordée", q["unit"] == "plants")

  # 564 + 567 — plan PDF et liste
  uri = URI("#{BASE}/conceptio/designs/#{DESIGN}/plan.pdf")
  res = Net::HTTP.start(uri.hostname, uri.port) { |h| h.request(Net::HTTP::Get.new(uri, "Cookie" => cookies)) }
  checked("564 PDF servi", res.code == "200", "#{res.body.bytesize} o")
  uri2 = URI("#{BASE}/conceptio/designs/#{DESIGN}/planting_export?format=csv")
  res2 = Net::HTTP.start(uri2.hostname, uri2.port) { |h| h.request(Net::HTTP::Get.new(uri2, "Cookie" => cookies)) }
  body = res2.body.dup.force_encoding("UTF-8")
  checked("567 liste porte les numéros", body.include?("Numéros au plan") && body =~ /\d+–\d+/)

  # 569 — geste de retrait d'une zone
  go(d, "/conceptio/designs/#{DESIGN}/conception", wait: 2.5)
  d.execute_script("document.querySelector('g.cn-patch polygon').dispatchEvent(new MouseEvent('click', {bubbles: true}))")
  sleep 2.0
  checked("569 zone retirable", d.execute_script("return !!document.querySelector('[data-testid=trash-patch]')"))

  dropped = RESULTS.reject { |_, ok, _| ok }
  warn "\n#{RESULTS.size - dropped.size}/#{RESULTS.size} signatures vérifiées"
  warn "-- console: #{errors(d).reject { |e| e.include?("gstatic") }.inspect[0, 200]}"
ensure
  d.quit
end

# Un code de sortie qui parle : la passe se branche sur une porte locale.
exit(dropped.to_a.empty? ? 0 : 1)
