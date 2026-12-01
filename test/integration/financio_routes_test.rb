require "test_helper"

# ISC-1510 — la lentille Finances ne modifie rien, sauf deux choses nommées :
# « signaler une dépense prévue » (création et retrait par son auteur) et la
# relecture de ce que le contrôle nocturne des Semos a retenu (ISC-1610 :
# valider ou écarter une ligne d'heures, le geste du groupe de pilotage). Ce banc
# parcourt TOUTES les routes sous /financio et échoue sur tout autre verbe
# qu'un GET — une écriture ajoutée demain devra venir ici se justifier.
class FinancioRoutesTest < ActiveSupport::TestCase
  ALLOWED_WRITES = {
    "financio/planned_expenses#create" => "POST",
    "financio/planned_expenses#destroy" => "DELETE",
    "financio/semos_flags#clear" => "PATCH",
    "financio/semos_flags#reject" => "PATCH"
  }.freeze

  test "toutes les routes de la lentille sont en lecture, sauf la dépense prévue et la relecture des Semos" do
    routes = Rails.application.routes.routes.select { _1.path.spec.to_s.start_with?("/financio") }
    assert routes.any?, "aucune route /financio trouvée"
    routes.each do |route|
      verb = route.verb.to_s
      key = "#{route.defaults[:controller]}##{route.defaults[:action]}"
      next if verb == "GET"
      assert_equal ALLOWED_WRITES[key], verb, "#{verb} #{route.path.spec} (#{key}) n'est pas une écriture autorisée de la lentille Finances"
    end
  end
end
