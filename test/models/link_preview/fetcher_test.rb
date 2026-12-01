require "test_helper"

# Les gardes anti-SSRF de la récupération des aperçus de liens (#1445). Aucun
# réseau : le résolveur DNS et le transport HTTP sont des doublures.
class LinkPreview::FetcherTest < ActiveSupport::TestCase
  HTML = ->(type = "text/html; charset=utf-8") { [ 200, { "content-type" => type }, "<title>Ok</title>" ] }
  PAGE = ->(type) { type == "text/html" }

  def fetcher(dns = {}, &transport)
    appels = []
    f = LinkPreview::Fetcher.new(
      resolveur: ->(hote) { dns.fetch(hote, [ "93.184.216.34" ]) },
      transport: ->(uri, ip, _max) { appels << [ uri.to_s, ip ]; (transport || ->(*) { HTML.call }).call(uri, ip) }
    )
    [ f, appels ]
  end

  def refuse(url, dns = {}, &transport)
    f, appels = fetcher(dns, &transport)
    assert_raises(LinkPreview::Fetcher::Refus, url) { f.get(url, accepte: PAGE, max_octets: 1000) }
    appels
  end

  test "une page publique passe, et la connexion vise l'adresse VÉRIFIÉE" do
    f, appels = fetcher
    reponse = f.get("https://exemple.org/page", accepte: PAGE, max_octets: 1000)
    assert_equal "text/html", reponse.content_type
    assert_equal "utf-8", reponse.charset
    assert_equal [ [ "https://exemple.org/page", "93.184.216.34" ] ], appels
  end

  test "localhost, 10.x, 192.168.x, 172.16.x, 169.254.x et ::1 sont refusés AVANT toute connexion" do
    {
      "http://localhost/admin" => { "localhost" => [ "127.0.0.1" ] },
      "http://interne.test/" => { "interne.test" => [ "10.0.0.5" ] },
      "http://box.test/" => { "box.test" => [ "192.168.1.1" ] },
      "http://docker.test/" => { "docker.test" => [ "172.17.0.1" ] },
      "http://metadata.test/latest/meta-data" => { "metadata.test" => [ "169.254.169.254" ] },
      "http://v6.test/" => { "v6.test" => [ "::1" ] },
      "http://mappe.test/" => { "mappe.test" => [ "::ffff:127.0.0.1" ] },
      # Un nom qui a UNE adresse publique et une interne ne passe pas non plus.
      "http://mixte.test/" => { "mixte.test" => [ "93.184.216.34", "10.1.2.3" ] }
    }.each do |url, dns|
      assert_empty refuse(url, dns), "#{url} n'aurait pas dû être contacté"
    end
  end

  test "les adresses IP littérales internes sont refusées" do
    %w[http://127.0.0.1/ http://169.254.169.254/latest http://10.0.0.1/ http://[::1]/ http://0.0.0.0/].each do |url|
      assert_empty refuse(url), url
    end
  end

  test "un nom hors des limites DNS est refusé AVANT toute résolution (CVE-2026-80213)" do
    resolus = []
    f = LinkPreview::Fetcher.new(resolveur: ->(hote) { resolus << hote; [ "93.184.216.34" ] }, transport: ->(*) { HTML.call })
    [ "http://#{"a" * 64}.exemple.org/", "http://#{([ "abc" ] * 70).join(".")}.org/" ].each do |url|
      assert_raises(LinkPreview::Fetcher::Refus, url) { f.get(url, accepte: PAGE, max_octets: 1000) }
    end
    assert_empty resolus
    assert f.get("https://#{"a" * 63}.exemple.org/", accepte: PAGE, max_octets: 1000)
  end

  test "schéma et port : http(s) sur 80/443 seulement" do
    assert_empty refuse("ftp://exemple.org/fichier")
    assert_empty refuse("file:///etc/passwd")
    assert_empty refuse("http://exemple.org:8080/")
    assert_empty refuse("https://exemple.org:22/")
  end

  test "une redirection vers le réseau interne est refusée" do
    appels = refuse("https://exemple.org/court", { "exemple.org" => [ "93.184.216.34" ], "interne.test" => [ "10.0.0.9" ] }) do |uri, _ip|
      uri.host == "exemple.org" ? [ 302, { "location" => "http://interne.test/secret" }, "" ] : HTML.call
    end
    assert_equal [ "https://exemple.org/court" ], appels.map(&:first)
  end

  test "trois redirections au plus" do
    appels = refuse("https://exemple.org/0") do |uri, _ip|
      [ 301, { "location" => "/#{uri.path[1..].to_i + 1}" }, "" ]
    end
    assert_equal 4, appels.size
  end

  test "un type de contenu inattendu est refusé, et le corps est borné" do
    refuse("https://exemple.org/fichier.zip") { [ 200, { "content-type" => "application/zip" }, "PK" ] }
    f, = fetcher { [ 200, { "content-type" => "text/html" }, "x" * 5000 ] }
    assert_equal 1000, f.get("https://exemple.org/", accepte: PAGE, max_octets: 1000).corps.bytesize
  end

  test "une erreur HTTP est un refus" do
    refuse("https://exemple.org/absent") { [ 404, {}, "" ] }
  end
end
