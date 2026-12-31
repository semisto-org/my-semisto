# v2 : le « Prix » d'une session (`GET /api/v1/my/academy/sessions/:id/pricing`), lu
# comme la section « Prix » de l'écran v1 `trainings#edit` (#activity-price) : le
# prix de base (le PREMIER tarif de la formation, `ParticipantList#base_category`),
# son acompte, la TVA de la session et l'intitulé lu sur le formulaire public,
# puis les autres tarifs (l'exception : enfant, bourse…), chacun avec ce qui
# empêcherait de le supprimer, les packs d'inscription et le calcul du prix.
class AcademySessionPriceResource
  include Alba::Resource


  root_key :academy_session_prix

  attribute(:id) { |r| r[:page_session].list.id }
  attribute(:projet_id) { |r| r[:activity].id }
  attribute(:entete) do |r|
    ps = r[:page_session]
    { session: AcademySessionResource.session(ps), onglets: AcademySessionResource.onglets(ps, false),
      reglages: "/app/academy/sessions/#{ps.list.id}/settings" }
  end

  attribute :base do |r|
    base = r[:page_session].categories.first
    base && tarif(base)
  end
  attribute(:tva) { |r| r[:activity].vat_rate&.to_d&.to_f }
  # 2026-12-16 — la personne peut-elle payer en plusieurs fois au formulaire ?
  attribute(:spread) { |r| r[:activity].installments_allowed? }
  attribute(:default_label) { |_| I18n.t("training.price.default_label") }

  attribute :other_rates do |r|
    r[:page_session].categories.drop(1).map do |rec|
      reason, number = rec.recordable.removal_blocker
      tarif(rec).merge(
        quota: rec.recordable.quota,
        suppression: reason ? I18n.t("training.price.delete_blocked.#{reason}", count: number) : nil
      )
    end
  end

  # Les tarifs qu'un pack peut regrouper : `category_id` est l'id du TARIF
  # (recordable), celui des `items` d'un pack.
  attribute :pack_rates do |r|
    r[:page_session].categories.map { |rec| { category_id: rec.recordable_id, libelle: rec.recordable.label, price_cents: rec.recordable.price_cents.to_i } }
  end

  # Les packs d'inscription (section « Packs » de l'écran v1) : l'état d'abord
  # (prix, acompte, économie, composition, ventes et recette, sélections), comme
  # `participant_lists/training_packs/_pack`. Les sélections ne comptent que les
  # inscriptions vivantes (#1076).
  attribute :packs do |r|
    r[:list].children.where(recordable_type: "TrainingPack").active.includes(:recordable).order(:created_at).map do |rec|
      pack = rec.recordable
      {
        id: rec.id, nom: pack.name, price_cents: pack.price_cents.to_i, deposit_cents: pack.deposit_cents.to_i,
        economie_cents: [ pack.savings_cents, 0 ].max, instead_of_cents: pack.individual_total_cents, places: pack.seats,
        composition: pack.training_pack_items.includes(:participant_category).map do |i|
          { category_id: i.participant_category_id, libelle: i.participant_category.label, quantite: i.quantity }
        end,
        ventes: pack.sales_count, revenue_cents: pack.revenue_cents.to_i,
        selections: pack.active_registration_packs.includes(participant: :contact).map { |rp| { id: rp.id, nom: rp.participant.contact.display_name } }
      }
    end
  end

  # Les inscriptions vivantes de la session, à qui ajouter un pack (comme la v1).
  attribute :participants do |r|
    r[:list].children.where(recordable_type: "Participant").active.includes(recordable: :contact).order(:created_at)
            .map { |rec| { id: rec.id, nom: rec.recordable.contact.display_name } }
  end
  # Le calcul du prix (section « Calcul du prix » de l'écran v1) : les entrées et
  # les résultats de `PriceEstimate#as_json` (mêmes chiffres que l'écran), d'où
  # il vient et ce qu'en dit l'écran, si l'on peut repartir du modèle du type,
  # le taux du pot commun (nil hors règle), les unités et le libellé par défaut
  # de chaque genre de ligne.
  attribute :calcul do |r|
    a = r[:activity]
    estimate = a.price_estimate_view
    {
      estimation: estimate.as_json,
      source: I18n.t("price_estimate.source.#{estimate.source}", type: a.training_type&.name),
      distribute: estimate.source == "session" && a.training_type&.cost_model.present?,
      shared_pot_rate: ApplicationController.helpers.price_estimate_contribution_rate(a)&.to_f,
      kinds: PriceEstimate::KINDS.to_h do |k|
        [ k, { libelle: I18n.t("price_estimate.kinds.#{k}"), unit: I18n.t("price_estimate.units.#{k}", default: I18n.t("price_estimate.units.other")) } ]
      end
    }
  end

  def tarif(rec)
    c = rec.recordable
    { id: rec.id, libelle: c.label, price_cents: c.price_cents.to_i, deposit_cents: c.deposit_cents.to_i }
  end
end
