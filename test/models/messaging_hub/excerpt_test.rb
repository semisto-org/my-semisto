require "test_helper"

# L'extrait d'un résultat de recherche, partagé par l'écran v1 et l'API v2.
class MessagingHub::ExcerptTest < ActiveSupport::TestCase
  test "un texte court reste entier" do
    assert_equal "Tout tient ici", MessagingHub::Excerpt.fenetre("  Tout   tient ici ", %w[tient])
  end

  test "un long texte : 220 caractères qui commencent un tiers avant le premier mot trouvé, accents et casse ignorés" do
    text = ("a" * 300) + " Pépinière " + ("b" * 300)
    excerpt = MessagingHub::Excerpt.fenetre(text, %w[PEPINIERE])
    assert excerpt.start_with?("…") && excerpt.end_with?("…")
    assert_equal 220 + 2, excerpt.length
    assert_equal 1 + 220 / 3, excerpt.index("Pépinière"), "le mot arrive après environ un tiers de la fenêtre"
  end

  test "au début du texte : pas de « … » devant ; le premier des mots trouvés décide" do
    text = "Haie au début. #{"x" * 400} poiriers"
    excerpt = MessagingHub::Excerpt.fenetre(text, %w[poiriers haie])
    assert excerpt.start_with?("Haie")
    assert excerpt.end_with?("…")
  end

  test "une lettre qui se replie en deux (œ) ne décale pas la fenêtre" do
    text = ("œ" * 200) + " cible " + ("z" * 300)
    excerpt = MessagingHub::Excerpt.fenetre(text, %w[cible])
    assert_equal 1 + 220 / 3, excerpt.index("cible")
  end

  test "sans mot trouvé, la fenêtre part du début" do
    assert MessagingHub::Excerpt.fenetre("y" * 300, %w[absent]).start_with?("yyy")
  end
end
