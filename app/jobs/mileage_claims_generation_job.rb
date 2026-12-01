# #749 — le 1er du mois, Terranova rembourse les kilomètres tout seul.
#
# Décision Michael du 2026-08-19 : la saisie manuelle de note de frais disparaît.
# Les kilomètres se posent sur le timesheet, et ce job en fait, par membre, UNE
# note déjà approuvée (la pièce comptable, trajet détaillé) PLUS la dépense
# « prête au paiement ». Michael n'a plus qu'à virer et rapprocher.
#
# Ce qu'il ramasse : toute ligne à km > 0 **non encore liée à une note** et datée
# jusqu'à la fin du mois écoulé. « Jusqu'à » et non « pendant » : une saisie
# tardive d'un mois précédent doit être remboursée au passage suivant, sinon elle
# ne le serait jamais. C'est aussi ce qui rend le job idempotent — un second
# lancement ne trouve plus rien, puisque tout est lié.
#
# Les bornes se calculent dans le FUSEAU DU HUB : le conteneur de production
# tourne en UTC, et « fin du mois » à Bruxelles n'est pas « fin du mois » à UTC.
#
# N'EST PLUS PROGRAMMÉ depuis le 2026-09-29 (décision Michael) : le remboursement
# des km suit le circuit habituel, hors de Terranova. Le job reste pour un usage
# manuel en console ; ne pas le remettre dans config/recurring.yml sans décider
# d'abord du sort des km historiques (importés depuis février, en partie déjà
# remboursés) — il les ramasserait tous au premier passage.
class MileageClaimsGenerationJob < ApplicationJob
  queue_as :default

  # `on:` — la date qui donne le mois COUVERT (le mois précédent). Paramétrable
  # pour les tests et pour un rattrapage manuel en console.
  def perform(on: Date.current)
    Hub.find_each { |hub| generate_for_hub(hub, on: on) }
  end

  private

  def generate_for_hub(hub, on:)
    limite, periode = window(hub, on)

    lignes_par_membre(hub, limite).each do |user, lignes|
      MileageClaim.generate_for!(hub: hub, user: user, timesheets: lignes, period: periode)
    end
  end

  # La borne HAUTE (fin du mois écoulé, dans le fuseau du hub) et le libellé de
  # période de la note.
  def window(hub, on)
    zone = ActiveSupport::TimeZone[hub.timezone.presence || "UTC"] || Time.zone
    aujourdhui = zone.parse(on.to_s)&.to_date || on
    mois = aujourdhui.prev_month
    [ mois.end_of_month, mois.strftime("%Y-%m") ]
  end

  # Les lignes remboursables du hub, groupées par membre. On passe par les
  # `Recording` pour rester dans le périmètre du hub — un `Timesheet` ne connaît
  # pas son hub, c'est son recording qui le porte via son bucket.
  def lignes_par_membre(hub, limite)
    recordings = Recording.active.where(recordable_type: "Timesheet")
                          .where(bucket_id: hub.projects.select(:id))
                          .preload(:bucket, recordable: :user)

    recordings.filter_map { |r| r.recordable }
              .select { |t| t.kilometers.to_i.positive? && t.mileage_claim_id.nil? && t.worked_on && t.worked_on <= limite }
              .group_by(&:user)
              .reject { |user, _| user.nil? }
  end
end
