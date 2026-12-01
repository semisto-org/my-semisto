require "test_helper"

# La charte Semos (epic #826, P54, D32) : un texte versionné dont les valeurs
# viennent de la règle en vigueur.
class SemosCharterTest < ActiveSupport::TestCase
  setup do
    @policy = SemosPolicy.new(SemosPolicy::RATIFIED_2026_09_20.merge(hub: hubs(:wallonie), effective_from: Date.current))
  end

  # Le texte de la charte a changé ? Chacun a accepté une version PRÉCISE.
  # Si le fond change : monter SemosCharter::VERSION (tout le monde ré-accepte).
  # Puis, dans les deux cas, consigner la nouvelle empreinte dans SOURCE_DIGESTS.
  test "le texte de la charte ne change pas sans que sa version le dise" do
    assert_equal SemosCharter::SOURCE_DIGESTS[SemosCharter::VERSION], SemosCharter.source_digest,
      "Le texte de la charte Semos a changé. Monte SemosCharter::VERSION si le fond change " \
      "(chaque membre devra ré-accepter), puis inscris l'empreinte " \
      "#{SemosCharter.source_digest} dans SemosCharter::SOURCE_DIGESTS[#{SemosCharter::VERSION}]."
  end

  test "douze articles, valeurs de la règle insérées" do
    charter = SemosCharter.new(@policy)
    assert_equal 12, charter.articles.size
    assert_equal (1..12).to_a, charter.articles.map(&:number)
    text = charter.to_text
    assert_match(/\ALa charte des Semos — version #{SemosCharter::VERSION}\n/, text)
    refute_match(/%\{/, text, "aucune valeur oubliée")
    assert_includes text, "Chaque membre reçoit 5 Semos"
    assert_includes text, "perd 3 %"
    assert_includes text, "jusqu'à −5 Semos"
    assert_includes text, "étalé sur 10 ans"
  end

  test "changer une valeur de la règle change le texte rendu, pas la version" do
    before = SemosCharter.new(@policy)
    before_digest = before.digest
    @policy.demurrage_rate_bp = 200
    @policy.history_spread_months = 18
    after = SemosCharter.new(@policy)
    assert_equal before.version, after.version
    refute_equal before_digest, after.digest
    assert_includes after.to_text, "perd 2 %"
    assert_includes after.to_text, "étalé sur 18 mois"
  end
end
