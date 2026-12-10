# v2 : le formulaire d'un code promo de l'Academy, pour en créer un ou le modifier
# (`GET /api/v1/my/academy/codes-promo/nouveau` et `…/codes-promo/:id`), comme
# l'écran v1 `/academio/promo_codes/:id/edit` : le code, son libellé, les trois
# façons de réduire (prix final, pourcentage, montant retiré), les activités où il
# s'applique, la validité, le plafond d'utilisations et l'état. Les écritures
# passent par `POST`, `PATCH` et `DELETE /api/v1/academio/promo_codes`, les mêmes
# que l'écran v1 (même garde `academio`, même hub).
class AcademyCodePromoResource
  include Alba::Resource

  Page = Data.define(:code, :utilisations, :activites)

  root_key :academy_code_promo

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:sous_onglets) { |_| AcademyActivitiesResource.sous_onglets(:settings) }
  attribute(:retour) { |_| Academio::LiensReact.codes_promo }
  attribute(:utilisations, &:utilisations)
  attribute(:activites_proposables) { |p| p.activites.map { |a| { id: a.id, nom: a.name } } }

  attribute :code do |p|
    code = p.code
    next nil unless code

    {
      id: code.id,
      code: code.code,
      libelle: code.label.to_s,
      genre: code.discount_kind,
      pourcentage: code.percent_off.to_s,
      montant_retire: (AcademyCodePromoResource.euros(code) if code.discount_kind == "amount").to_s,
      prix_cible: (AcademyCodePromoResource.euros(code) if code.discount_kind == "price").to_s,
      du: code.starts_on.to_s,
      au: code.ends_on.to_s,
      max_utilisations: code.max_uses.to_s,
      actif: code.active ? true : false,
      activites: code.promo_code_activities.map(&:project_id),
      # Un code déjà servi ne se supprime pas (les inscriptions le citent) : on le désactive.
      supprimable: code.participants.none?
    }
  end

  # Le montant saisi en euros : « 790 », « 790,50 » (le formulaire accepte la virgule).
  def self.euros(code)
    cents = code.amount_cents
    return nil if cents.nil?

    (cents % 100).zero? ? (cents / 100).to_s : format("%.2f", cents / 100.0)
  end
end
