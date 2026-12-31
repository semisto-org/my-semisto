# v2 : « Réglages › Codes promo » de l'Academy (`GET /api/v1/my/academy/promo-codes`),
# comme l'écran v1 `/academio/promo_codes` le montre : le code, ce qu'il retire,
# son état, ses activités, son libellé, sa validité et ses utilisations. La
# création, l'édition et la suppression ont leur écran React.
class AcademyPromoCodesResource
  include Alba::Resource

  HELP = ApplicationController.helpers

  Page = Data.define(:codes, :uses)

  root_key :academy_promo_codes

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:subtabs) { |_| AcademyActivitiesResource.subtabs(:settings) }
  attribute(:actions) { |_| { new_item: Academio::ReactLinks.new_promo_code } }
  attribute :codes do |p|
    p.codes.map do |code|
      used = p.uses[code.id].to_i
      state = code.state
      {
        id: code.id,
        code: code.code,
        reduction: code.summary,
        state: state.to_s,
        state_label: I18n.t("academio.promo_codes.states.#{state}"),
        activities: code.activities.map(&:name).sort,
        label: code.label.presence,
        validite: (HELP.academio_promo_validity(code) if code.starts_on || code.ends_on),
        uses: used,
        uses_label: code.max_uses ? I18n.t("academio.promo_codes.uses_of", count: used, max: code.max_uses) : I18n.t("academio.promo_codes.uses", count: used),
        edit: Academio::ReactLinks.promo_code(code.id)
      }
    end
  end
end
