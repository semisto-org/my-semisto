require "test_helper"

# 7b.4-V1 T8b (ISC-500) — la RÉSISTANCE du client WalOnMap, après le retour de
# Michael du 2026-08-12 : sur « Les 4 Sources », poser l'ancrage Lambert 72
# tournait longtemps puis échouait. Les logs de production ont nommé la cause
# (`HTTP 504`, `HTTP 502`, `Net::ReadTimeout`) : le Géoportail rendait les armes
# sous 144 requêtes lancées par 8 fils, et un seul pixel refusé emportait tout le
# relevé. Ce banc tient les trois garanties du correctif — sans toucher le réseau.
class WalOnMapClientTest < ActiveSupport::TestCase
  # Minitest 6 n'embarque plus minitest/mock : stub manuel, restauré en ensure.
  # Le remplacement passe en ARGUMENT (Ruby n'accepte pas deux blocs).
  def stubbing(name, replacement)
    singleton = WalOnMapClient.singleton_class
    original = WalOnMapClient.method(name)
    singleton.send(:define_method, name) { |*args, **kwargs| replacement.call(*args, **kwargs) }
    yield
  ensure
    singleton.send(:define_method, name, original)
  end

  test "un trou isolé se comble par la moyenne de ses voisins" do
    grid = [ [ 100.0, 102.0, 104.0 ],
             [ 106.0, nil, 108.0 ],
             [ 110.0, 112.0, 114.0 ] ]

    comblee = WalOnMapClient.fill_holes(grid)

    assert_equal 107.0, comblee[1][1], "la moyenne des huit voisins connus"
    assert_nil comblee.flatten.find(&:nil?), "plus aucun trou"
  end

  test "deux trous côte à côte se comblent au second tour" do
    grid = [ [ 200.0, 200.0, 200.0 ],
             [ 200.0, nil, nil ],
             [ 200.0, 200.0, 200.0 ] ]

    comblee = WalOnMapClient.fill_holes(grid)

    assert_nil comblee.flatten.find(&:nil?)
    assert comblee.flatten.all? { |v| (v - 200.0).abs < 1 }, "un plateau reste un plateau"
  end

  test "quelques pixels perdus ne tuent pas le relevé" do
    perdus = 0
    grille = nil
    # Trois pixels refusés sur 144 : sous le seuil, donc comblés.
    stubbing(:sample_altitude, ->(_x, _y, **) { (perdus += 1) <= 3 ? nil : 150.0 }) do
      grille = WalOnMapClient.fetch_grid(xmin: 186_000, ymin: 112_000, xmax: 186_200, ymax: 112_100)
    end

    assert_equal 9, grille.size
    assert_equal 16, grille.first.size
    assert_nil grille.flatten.find(&:nil?), "les trous sont comblés, pas propagés"
  end

  test "un Géoportail massivement muet fait échouer HONNÊTEMENT" do
    # Mieux vaut un refus lisible à l'écran que des courbes de niveau
    # interpolées sur un tiers de trous : ce ne serait plus un relevé.
    erreur = nil
    stubbing(:sample_altitude, ->(_x, _y, **) { nil }) do
      erreur = assert_raises(WalOnMapClient::Unavailable) do
        WalOnMapClient.fetch_grid(xmin: 186_000, ymin: 112_000, xmax: 186_200, ymax: 112_100)
      end
    end
    assert_match(/refusés par le Géoportail/, erreur.message)
  end

  test "un 504 est réessayé, puis le pixel est abandonné sans faire tomber le reste" do
    appels = 0
    faux_http = Object.new
    faux_http.define_singleton_method(:request) do |_req|
      appels += 1
      Net::HTTPGatewayTimeout.new("1.1", "504", "Gateway Time-out")
    end

    original = Net::HTTP.method(:start)
    Net::HTTP.singleton_class.send(:define_method, :start) { |*_a, **_k, &blk| blk.call(faux_http) }
    valeur = WalOnMapClient.request_altitude(186_000.0, 112_000.0, bbox: [ 0, 0, 1, 1 ])

    assert_nil valeur, "après trois refus, ce pixel est inconnu — pas zéro, pas une exception"
    assert_equal WalOnMapClient::ATTEMPTS, appels, "trois tentatives, pas une seule"
  ensure
    Net::HTTP.singleton_class.send(:define_method, :start, original) if original
  end

  test "un pixel hors couverture reste une mesure à zéro, sans réessai" do
    appels = 0
    corps = { "results" => [ { "attributes" => { "Stretch.Pixel Value" => "NoData" } } ] }.to_json
    reponse = Net::HTTPOK.new("1.1", "200", "OK")
    reponse.define_singleton_method(:body) { corps }
    faux_http = Object.new
    faux_http.define_singleton_method(:request) { |_req| appels += 1; reponse }

    original = Net::HTTP.method(:start)
    Net::HTTP.singleton_class.send(:define_method, :start) { |*_a, **_k, &blk| blk.call(faux_http) }
    valeur = WalOnMapClient.request_altitude(186_000.0, 112_000.0, bbox: [ 0, 0, 1, 1 ])

    assert_equal 0.0, valeur
    assert_equal 1, appels, "« hors couverture » n'est pas une panne : on ne réessaie pas"
  ensure
    Net::HTTP.singleton_class.send(:define_method, :start, original) if original
  end
end
