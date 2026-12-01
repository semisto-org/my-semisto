require "test_helper"

# Décision Michael du 2026-09-29 : le remboursement des kilomètres suit le
# circuit habituel, hors de Terranova. Le job #749 reste dans le code, mais il
# ne doit plus être PROGRAMMÉ : au premier passage, il ramasserait tous les km
# importés depuis février (5 141 km le 28/09), dont une partie a déjà été
# remboursée — un double remboursement. Ce test empêche de le remettre dans
# config/recurring.yml sans avoir d'abord tranché le sort de cet historique.
class MileageClaimsNotScheduledTest < ActiveSupport::TestCase
  test "le job des notes de frais kilométriques n'est programmé dans aucun environnement" do
    config = YAML.safe_load_file(Rails.root.join("config/recurring.yml"), aliases: true)
    programmes = config.values.compact.flat_map { |taches| taches.values.map { _1["class"] } }
    assert_includes programmes, "StripeMonthlyFeesJob", "le fichier est bien celui des tâches récurrentes"
    assert_not_includes programmes, "MileageClaimsGenerationJob"
  end
end
