# v2 : « Réglages › Codes promo » de l'Academy (`GET /api/v1/my/academy/codes-promo`),
# comme l'écran v1 `/academio/promo_codes` le montre : le code, ce qu'il retire,
# son état, ses activités, son libellé, sa validité et ses utilisations. La
# création, l'édition et la suppression ont leur écran React.
class AcademyCodesPromoResource
  include Alba::Resource

  AIDE = ApplicationController.helpers

  Page = Data.define(:codes, :utilisations)

  root_key :academy_codes_promo

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:sous_onglets) { |_| AcademyActivitiesResource.sous_onglets(:settings) }
  attribute(:actions) { |_| { nouveau: Academio::LiensReact.code_promo_neuf } }
  attribute :codes do |p|
    p.codes.map do |code|
      utilise = p.utilisations[code.id].to_i
      etat = code.state
      {
        id: code.id,
        code: code.code,
        reduction: code.summary,
        etat: etat.to_s,
        etat_libelle: I18n.t("academio.promo_codes.states.#{etat}"),
        activites: code.activities.map(&:name).sort,
        libelle: code.label.presence,
        validite: (AIDE.academio_promo_validity(code) if code.starts_on || code.ends_on),
        utilisations: utilise,
        utilisations_libelle: code.max_uses ? I18n.t("academio.promo_codes.uses_of", count: utilise, max: code.max_uses) : I18n.t("academio.promo_codes.uses", count: utilise),
        modifier: Academio::LiensReact.code_promo(code.id)
      }
    end
  end
end
