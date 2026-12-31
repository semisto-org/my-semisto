# v2 : le modèle de coûts d'un type d'activité (`GET /api/v1/my/academy/types/:id/costs`),
# pour l'écran React `/app/academy/types/:id/costs`. C'est le calculateur de l'écran
# v1 `/academio/types/:id/edit` (`price_estimates/_calculator`) : les coûts habituels
# d'une session du type, qui pré-remplissent le calcul du prix de chaque session.
# Même forme que le bloc `calcul` du prix d'une session (`AcademySessionPriceResource`),
# pour que l'écran réutilise le même calculateur ; ici rien à « repartir » ni à
# « appliquer », et pas de pot commun (il dépend d'une session).
# L'écriture passe par `PATCH /api/v1/academio/types/:type_id/cost_model`.
class AcademyTypeCostsResource
  include Alba::Resource

  root_key :academy_type_couts

  attribute(:type) do |t|
    { id: t.id, nom: t.name, couleur: t.color, url: "/app/academy/types/#{t.id}" }
  end

  attribute :calcul do |t|
    estimate = PriceEstimate.for_type(t)
    {
      estimation: estimate.as_json,
      # Pas de bandeau sur l'écran du type, comme la v1 (`source_note: nil`) : les phrases
      # de `price_estimate.source` parlent d'une session.
      source: nil,
      distribute: false,
      shared_pot_rate: nil,
      kinds: PriceEstimate::KINDS.to_h do |k|
        [ k, { libelle: I18n.t("price_estimate.kinds.#{k}"), unit: I18n.t("price_estimate.units.#{k}", default: I18n.t("price_estimate.units.other")) } ]
      end
    }
  end

  attribute(:liens) do |t|
    { catalogue: "/app/academy/types", fiche: "/app/academy/types/#{t.id}", activite: AcademyTypesResource.page(t.id) }
  end
end
