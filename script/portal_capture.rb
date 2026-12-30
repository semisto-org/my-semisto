# Capture et MESURE d'un écran DU PORTAIL MEMBRE (My Semisto).
#
# Pourquoi ce script existe : `visual_capture.rb` ouvre une session UTILISATEUR.
# Le portail a un sujet et un cookie propres — toute URL `/my/…` y répond par une
# redirection vers `/my/login`. Il photographiait donc l'écran de connexion en
# croyant tenir la page demandée (attrapé le 2026-08-11 : ses oracles décrivaient
# le décor du login, pas la page).
#
# Ici, la session est ouverte avec un LIEN DE CONNEXION MEMBRE, et les mêmes
# oracles de débordement sont rendus (innerWidth / scrollWidth / scrollX).
#
# Usage :
#   TOKEN=$(bin/rails runner 'print MySemisto::Token.login_link(Member.find(1))')
#   BASE=http://localhost:3210 TOKEN="$TOKEN" bundle exec ruby script/portal_capture.rb \
#     jardin:/my/designs/3 login:/my/login
#
# Sorties : tmp/visual/<slug>-<viewport>.png
require "selenium-webdriver"
require "base64"
require "fileutils"

BASE = ENV.fetch("BASE", "http://localhost:3210")
TOKEN = ENV.fetch("TOKEN")
FileUtils.mkdir_p("tmp/visual")

[ [ "desktop", 1440, 900 ], [ "mobile", 390, 844 ] ].each do |name, w, h|
  opts = Selenium::WebDriver::Chrome::Options.new
  opts.add_argument("--headless=new"); opts.add_argument("--hide-scrollbars")
  opts.add_argument("--force-prefers-reduced-motion"); opts.add_argument("--window-size=#{w},#{h}")
  d = Selenium::WebDriver.for(:chrome, options: opts)
  begin
    d.execute_cdp("Emulation.setDeviceMetricsOverride", "width" => w, "height" => h,
                  "deviceScaleFactor" => 1, "mobile" => w < 500) if d.execute_script("return innerWidth") != w
    d.navigate.to("#{BASE}/my/auth/verify?token=#{TOKEN}"); sleep 2
    ARGV.each do |arg|
      slug, path = arg.split(":", 2)
      d.navigate.to("#{BASE}#{path}"); sleep 1.2
      inner = d.execute_script("return innerWidth")
      sw = d.execute_script("return document.documentElement.scrollWidth")
      sx = d.execute_script("const y=scrollY; scrollTo(200,y); const x=scrollX; scrollTo(0,y); return x")
      state = (sw > inner || sx > 0) ? "⚠️ débordement (sw=#{sw} sx=#{sx})" : "OK"
      data = d.execute_cdp("Page.captureScreenshot", "format" => "png", "captureBeyondViewport" => false)
      File.binwrite("tmp/visual/#{slug}-#{name}.png", Base64.decode64(data["data"]))
      puts "#{slug} #{name}: #{inner}px — #{state}"
    end
  ensure
    d.quit
  end
end
