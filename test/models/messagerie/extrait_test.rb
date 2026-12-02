require "test_helper"

# L'extrait d'un résultat de recherche, partagé par l'écran v1 et l'API v2.
class Messagerie::ExtraitTest < ActiveSupport::TestCase
  test "un texte court reste entier" do
    assert_equal "Tout tient ici", Messagerie::Extrait.fenetre("  Tout   tient ici ", %w[tient])
  end

  test "un long texte : 220 caractères qui commencent un tiers avant le premier mot trouvé, accents et casse ignorés" do
    texte = ("a" * 300) + " Pépinière " + ("b" * 300)
    extrait = Messagerie::Extrait.fenetre(texte, %w[PEPINIERE])
    assert extrait.start_with?("…") && extrait.end_with?("…")
    assert_equal 220 + 2, extrait.length
    assert_equal 1 + 220 / 3, extrait.index("Pépinière"), "le mot arrive après environ un tiers de la fenêtre"
  end

  test "au début du texte : pas de « … » devant ; le premier des mots trouvés décide" do
    texte = "Haie au début. #{"x" * 400} poiriers"
    extrait = Messagerie::Extrait.fenetre(texte, %w[poiriers haie])
    assert extrait.start_with?("Haie")
    assert extrait.end_with?("…")
  end

  test "une lettre qui se replie en deux (œ) ne décale pas la fenêtre" do
    texte = ("œ" * 200) + " cible " + ("z" * 300)
    extrait = Messagerie::Extrait.fenetre(texte, %w[cible])
    assert_equal 1 + 220 / 3, extrait.index("cible")
  end

  test "sans mot trouvé, la fenêtre part du début" do
    assert Messagerie::Extrait.fenetre("y" * 300, %w[absent]).start_with?("yyy")
  end
end
