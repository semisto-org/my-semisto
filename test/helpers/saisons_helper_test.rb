require "test_helper"

# Redesign 2026-10-24 (PR 10) — la saison de l'accueil, et ses quatre bornes.
class SaisonsHelperTest < ActionView::TestCase
  include SaisonsHelper

  test "les quatre bornes, la veille et le jour même" do
    { "2026-03-20" => :hiver, "2026-03-21" => :printemps,
      "2026-06-20" => :printemps, "2026-06-21" => :ete,
      "2026-09-22" => :ete, "2026-09-23" => :automne,
      "2026-12-20" => :automne, "2026-12-21" => :hiver,
      "2027-01-15" => :hiver }.each do |jour, attendu|
      assert_equal attendu, saison_du_jour(Date.parse(jour)), jour
    end
  end

  test "la phrase dit la saison et le geste du moment" do
    assert_equal "Automne · la saison des plantations commence", saison_phrase(Date.new(2026, 10, 24))
    assert_equal "Hiver · on taille, on conçoit, on prépare les commandes", saison_phrase(Date.new(2026, 1, 10))
  end

  test "sans date, c'est le jour du fuseau du hub" do
    Current.hub = hubs(:wallonie)
    travel_to Time.utc(2026, 9, 22, 22, 30) do # 00 h 30 le 23 à Bruxelles
      assert_equal :automne, saison_du_jour
    end
  ensure
    Current.reset
  end
end
