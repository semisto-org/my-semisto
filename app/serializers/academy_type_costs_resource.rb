# v2 : le modèle de coûts d'un type d'activité (`GET /api/v1/my/academy/types/:id/costs`),
# pour l'écran React `/app/academy/types/:id/costs`. C'est le calculateur de l'écran
# v1 `/academio/types/:id/edit` (`price_estimates/_calculator`) : les coûts habituels
# d'une session du type, qui pré-remplissent le calcul du prix de chaque session.
# Même forme que le bloc `calculation` du prix d'une session (`AcademySessionPriceResource`),
# pour que l'écran réutilise le même calculateur ; ici rien à « repartir » ni à
# « appliquer », et pas de pot commun (il dépend d'une session).
# L'écriture passe par `PATCH /api/v1/academio/types/:type_id/cost_model`.
class AcademyTypeCostsResource
  include Alba::Resource

  root_key :academy_type_costs

  attribute(:type) do |t|
    { id: t.id, name: t.name, color: t.color, url: "/app/academy/types/#{t.id}" }
  end

  attribute :calculation do |t|
    estimate = PriceEstimate.for_type(t)
    {
      estimation: estimate.as_json,
      # Pas de bandeau sur l'écran du type, comme la v1 (`source_note: nil`) : les phrases
      # de `price_estimate.source` parlent d'une session.
      source: nil,
      distribute: false,
      shared_pot_rate: nil,
      kinds: PriceEstimate::KINDS.to_h do |k|
        [ k, { label: I18n.t("price_estimate.kinds.#{k}"), unit: I18n.t("price_estimate.units.#{k}", default: I18n.t("price_estimate.units.other")) } ]
      end
    }
  end

  attribute(:links) do |t|
    { catalogue: "/app/academy/types", record_sheet: "/app/academy/types/#{t.id}", activity: AcademyTypesResource.page(t.id) }
  end
end
