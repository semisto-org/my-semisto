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
    [ ::Plant::Comment, ::Plant::Thumb ].each do |template|
      assert_nil template.target_class("User"), "#{template} : une classe hors liste ne doit jamais sortir"
      assert_nil template.target_class("Kernel"), "#{template}"
      assert_nil template.target_class("Plant::Species; puts 1"), "#{template}"
      assert_nil template.target_class(nil), "#{template}"
      assert_nil template.target_class(""), "#{template}"
    end
  end

  test "les deux types autorisés donnent leur classe" do
    [ ::Plant::Comment, ::Plant::Thumb ].each do |template|
      assert_equal ::Plant::Species, template.target_class("Plant::Species"), "#{template}"
      assert_equal ::Plant::Variety, template.target_class("Plant::Variety"), "#{template}"
    end
  end

  # La liste close et la table doivent rester le MÊME ensemble : deux listes
  # divergent, et c'est la plus permissive qui gagne toujours.
  test "la liste de validation et la table de classes disent le même ensemble" do
    [ ::Plant::Comment, ::Plant::Thumb ].each do |template|
      assert_equal template::TARGET_TYPES.sort, template::TARGET_CLASSES.keys.sort, "#{template}"
      template::TARGET_TYPES.each { |t| assert_not_nil template.target_class(t), "#{template} : #{t}" }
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
    help = ApplicationController.helpers
    assert_equal "https://fr.wikipedia.org/wiki/Malus", help.safe_external_url("https://fr.wikipedia.org/wiki/Malus")
    assert_equal "http://exemple.org/a", help.safe_external_url("http://exemple.org/a")

    [ "javascript:alert(1)", "JaVaScRiPt:alert(1)", "data:text/html,<script>x</script>",
      "vbscript:msgbox", "//exemple.org/sans-schema", "pas une url du tout", "", nil ].each do |bad|
      assert_nil help.safe_external_url(bad), "#{bad.inspect} ne doit pas atterrir dans un href"
    end
  end

  # ── Redirection : on sort du site, mais seulement chez Stripe ───────────────

  test "seule une URL Stripe en https ouvre la redirection externe" do
    controller = ::Public::PaymentsController.new
    ok = %w[https://checkout.stripe.com/c/pay/abc https://pay.checkout.stripe.com/x]
    ko = [ "http://checkout.stripe.com/c/pay/abc",          # pas https
           "https://checkout.stripe.com.attaquant.net/pay", # le suffixe qui piège
           "https://attaquant.net/checkout.stripe.com",
           "https://stripe.com.evil/x", "javascript:alert(1)", "", nil ]

    ok.each { |u| assert controller.send(:stripe_checkout_url?, u), "#{u} devrait passer" }
    ko.each { |u| assert_not controller.send(:stripe_checkout_url?, u), "#{u.inspect} ne devrait PAS passer" }
  end
end
