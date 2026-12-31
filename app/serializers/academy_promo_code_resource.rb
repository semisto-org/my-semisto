# v2 : le formulaire d'un code promo de l'Academy, pour en créer un ou le modifier
# (`GET /api/v1/my/academy/promo-codes/new` et `…/codes-promo/:id`), comme
# l'écran v1 `/academio/promo_codes/:id/edit` : le code, son libellé, les trois
# façons de réduire (prix final, pourcentage, montant retiré), les activités où il
# s'applique, la validité, le plafond d'utilisations et l'état. Les écritures
# passent par `POST`, `PATCH` et `DELETE /api/v1/academio/promo_codes`, les mêmes
# que l'écran v1 (même garde `academio`, même hub).
class AcademyPromoCodeResource
  include Alba::Resource

  Page = Data.define(:code, :uses, :activities)

  root_key :academy_promo_code

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:subtabs) { |_| AcademyActivitiesResource.subtabs(:settings) }
  attribute(:return_to) { |_| Academio::ReactLinks.promo_codes }
  attribute(:uses, &:uses)
  attribute(:offerable_activities) { |p| p.activities.map { |a| { id: a.id, name: a.name } } }

  attribute :code do |p|
    code = p.code
    next nil unless code

    {
      id: code.id,
      code: code.code,
      label: code.label.to_s,
      kind: code.discount_kind,
      percentage: code.percent_off.to_s,
      removed_amount: (AcademyPromoCodeResource.euros(code) if code.discount_kind == "amount").to_s,
      target_price: (AcademyPromoCodeResource.euros(code) if code.discount_kind == "price").to_s,
      from: code.starts_on.to_s,
      until: code.ends_on.to_s,
      max_uses: code.max_uses.to_s,
      active: code.active ? true : false,
      activities: code.promo_code_activities.map(&:project_id),
      # Un code déjà servi ne se supprime pas (les inscriptions le citent) : on le désactive.
      deletable: code.participants.none?
    }
  end

  # Le montant saisi en euros : « 790 », « 790,50 » (le formulaire accepte la virgule).
  def self.euros(code)
    cents = code.amount_cents
    return nil if cents.nil?

    (cents % 100).zero? ? (cents / 100).to_s : format("%.2f", cents / 100.0)
  end
end
