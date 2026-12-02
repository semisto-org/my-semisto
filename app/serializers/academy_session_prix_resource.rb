# v2 : le « Prix » d'une session (`GET /api/v1/my/academy/sessions/:id/prix`), lu
# comme la section « Prix » de l'écran v1 `trainings#edit` (#activity-price) : le
# prix de base (le PREMIER tarif de la formation, `ParticipantList#base_category`),
# son acompte, la TVA de la session et l'intitulé lu sur le formulaire public,
# puis les autres tarifs (l'exception : enfant, bourse…), chacun avec ce qui
# empêcherait de le supprimer, et les packs d'inscription. Le calcul du prix se
# règle encore en v1 : son lien y mène.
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

  # Les tarifs qu'un pack peut regrouper : `categorie_id` est l'id du TARIF
  # (recordable), celui des `items` d'un pack.
  attribute :tarifs_pack do |r|
    r[:page_session].categories.map { |rec| { categorie_id: rec.recordable_id, libelle: rec.recordable.label, prix_cents: rec.recordable.price_cents.to_i } }
  end

  # Les packs d'inscription (section « Packs » de l'écran v1) : l'état d'abord
  # (prix, acompte, économie, composition, ventes et recette, sélections), comme
  # `participant_lists/training_packs/_pack`. Les sélections ne comptent que les
  # inscriptions vivantes (#1076).
  attribute :packs do |r|
    r[:list].children.where(recordable_type: "TrainingPack").active.includes(:recordable).order(:created_at).map do |rec|
      pack = rec.recordable
      {
        id: rec.id, nom: pack.name, prix_cents: pack.price_cents.to_i, acompte_cents: pack.deposit_cents.to_i,
        economie_cents: [ pack.savings_cents, 0 ].max, au_lieu_de_cents: pack.individual_total_cents, places: pack.seats,
        composition: pack.training_pack_items.includes(:participant_category).map do |i|
          { categorie_id: i.participant_category_id, libelle: i.participant_category.label, quantite: i.quantity }
        end,
        ventes: pack.sales_count, recette_cents: pack.revenue_cents.to_i,
        selections: pack.active_registration_packs.includes(participant: :contact).map { |rp| { id: rp.id, nom: rp.participant.contact.display_name } }
      }
    end
  end

  # Les inscriptions vivantes de la session, à qui ajouter un pack (comme la v1).
  attribute :participants do |r|
    r[:list].children.where(recordable_type: "Participant").active.includes(recordable: :contact).order(:created_at)
            .map { |rec| { id: rec.id, nom: rec.recordable.contact.display_name } }
  end
  attribute(:calcul_url) { |r| CHEMINS.edit_project_training_path(r[:activity], anchor: "price-calculator") }

  def tarif(rec)
    c = rec.recordable
    { id: rec.id, libelle: c.label, prix_cents: c.price_cents.to_i, acompte_cents: c.deposit_cents.to_i }
  end
end
