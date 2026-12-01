require "test_helper"

# Les gardes que brakeman signalait, et qui n'étaient tenues par rien de testé.
#
# Six des sept alertes du 2026-08-03 étaient des faux positifs : la liste blanche
# existait, mais passait par `constantize`, ou le nom de colonne venait d'une
# constante — deux formes qu'aucun analyseur ne sait suivre. Une garde qu'on ne
# peut pas lire est une garde qu'on finit par déplacer sans s'en apercevoir.
#
# Ce fichier est ce qui les tient désormais. La septième alerte (la redirection
# Stripe) est portée dans `config/brakeman.ignore` : c'est CE test qui la
# protège, pas le fichier d'exclusion.
class SecuriteGardesTest < ActionDispatch::IntegrationTest
  # ── Réflexion : un paramètre d'URL ne choisit pas une classe Ruby ───────────

  test "un type de cible inconnu ne donne aucune classe" do
    [ ::Plant::Comment, ::Plant::Thumb ].each do |modele|
      assert_nil modele.target_class("User"), "#{modele} : une classe hors liste ne doit jamais sortir"
      assert_nil modele.target_class("Kernel"), "#{modele}"
      assert_nil modele.target_class("Plant::Species; puts 1"), "#{modele}"
      assert_nil modele.target_class(nil), "#{modele}"
      assert_nil modele.target_class(""), "#{modele}"
    end
  end

  test "les deux types autorisés donnent leur classe" do
    [ ::Plant::Comment, ::Plant::Thumb ].each do |modele|
      assert_equal ::Plant::Species, modele.target_class("Plant::Species"), "#{modele}"
      assert_equal ::Plant::Variety, modele.target_class("Plant::Variety"), "#{modele}"
    end
  end

  # La liste close et la table doivent rester le MÊME ensemble : deux listes
  # divergent, et c'est la plus permissive qui gagne toujours.
  test "la liste de validation et la table de classes disent le même ensemble" do
    [ ::Plant::Comment, ::Plant::Thumb ].each do |modele|
      assert_equal modele::TARGET_TYPES.sort, modele::TARGET_CLASSES.keys.sort, "#{modele}"
      modele::TARGET_TYPES.each { |t| assert_not_nil modele.target_class(t), "#{modele} : #{t}" }
    end
  end

  # ── SQL : un nom de colonne n'est jamais interpolé sans être vérifié ────────

  test "une colonne inconnue est refusée avant d'atteindre PostgreSQL" do
    assert_raises(ArgumentError) { ::Plant::Vocabulary.jsonb_values_sql("edible_parts; DROP TABLE plant_species") }
    assert_raises(ArgumentError) { ::Plant::Vocabulary.jsonb_values_sql("colonne_qui_n_existe_pas") }
  end

  test "une vraie colonne passe, citée" do
    sql = ::Plant::Vocabulary.jsonb_values_sql("edible_parts")
    assert_includes sql, %("edible_parts"), "le nom doit être cité par l'adaptateur, pas collé tel quel"
    assert_includes sql, "jsonb_array_elements_text"
    # Et la requête tourne pour de vrai — un SQL bien formé mais faux ne se voit
    # qu'à l'exécution.
    assert_nothing_raised { ::Plant::Species.connection.select_values(sql) }
  end

  # ── href : une URL de fiche ne devient pas du JavaScript ────────────────────

  test "safe_external_url ne laisse passer que http et https" do
    aide = ApplicationController.helpers
    assert_equal "https://fr.wikipedia.org/wiki/Malus", aide.safe_external_url("https://fr.wikipedia.org/wiki/Malus")
    assert_equal "http://exemple.org/a", aide.safe_external_url("http://exemple.org/a")

    [ "javascript:alert(1)", "JaVaScRiPt:alert(1)", "data:text/html,<script>x</script>",
      "vbscript:msgbox", "//exemple.org/sans-schema", "pas une url du tout", "", nil ].each do |mauvaise|
      assert_nil aide.safe_external_url(mauvaise), "#{mauvaise.inspect} ne doit pas atterrir dans un href"
    end
  end

  # ── Redirection : on sort du site, mais seulement chez Stripe ───────────────

  test "seule une URL Stripe en https ouvre la redirection externe" do
    controleur = ::Public::PaymentsController.new
    ok = %w[https://checkout.stripe.com/c/pay/abc https://pay.checkout.stripe.com/x]
    ko = [ "http://checkout.stripe.com/c/pay/abc",          # pas https
           "https://checkout.stripe.com.attaquant.net/pay", # le suffixe qui piège
           "https://attaquant.net/checkout.stripe.com",
           "https://stripe.com.evil/x", "javascript:alert(1)", "", nil ]

    ok.each { |u| assert controleur.send(:stripe_checkout_url?, u), "#{u} devrait passer" }
    ko.each { |u| assert_not controleur.send(:stripe_checkout_url?, u), "#{u.inspect} ne devrait PAS passer" }
  end
end
