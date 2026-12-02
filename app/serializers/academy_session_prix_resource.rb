# v2 : le « Prix » d'une session (`GET /api/v1/my/academy/sessions/:id/prix`), lu
# comme la section « Prix » de l'écran v1 `trainings#edit` (#activity-price) : le
# prix de base (le PREMIER tarif de la formation, `ParticipantList#base_category`),
# son acompte, la TVA de la session et l'intitulé lu sur le formulaire public,
# puis les autres tarifs (l'exception : enfant, bourse…), chacun avec ce qui
# empêcherait de le supprimer. Les packs et le calcul du prix se règlent encore
# en v1 : leurs liens y mènent.
class AcademySessionPrixResource
  include Alba::Resource

  CHEMINS = Rails.application.routes.url_helpers

  root_key :academy_session_prix

  attribute(:id) { |r| r[:page_session].list.id }
  attribute(:projet_id) { |r| r[:activity].id }
  attribute(:entete) do |r|
    ps = r[:page_session]
    { session: AcademySessionResource.session(ps), onglets: AcademySessionResource.onglets(ps, false),
      reglages: "/app/academy/sessions/#{ps.list.id}/reglages" }
  end

  attribute :base do |r|
    base = r[:page_session].categories.first
    base && tarif(base)
  end
  attribute(:tva) { |r| r[:activity].vat_rate&.to_d&.to_f }
  attribute(:libelle_defaut) { |_| I18n.t("training.price.default_label") }

  attribute :autres_tarifs do |r|
    r[:page_session].categories.drop(1).map do |rec|
      raison, nombre = rec.recordable.removal_blocker
      tarif(rec).merge(
        quota: rec.recordable.quota,
        suppression: raison ? I18n.t("training.price.delete_blocked.#{raison}", count: nombre) : nil
      )
    end
  end

  attribute(:packs) { |r| r[:page_session].packs }
  attribute(:packs_url) { |r| CHEMINS.edit_project_training_path(r[:activity], anchor: "activity-packs") }
  attribute(:calcul_url) { |r| CHEMINS.edit_project_training_path(r[:activity], anchor: "price-calculator") }

  def tarif(rec)
    c = rec.recordable
    { id: rec.id, libelle: c.label, prix_cents: c.price_cents.to_i, acompte_cents: c.deposit_cents.to_i }
  end
end
