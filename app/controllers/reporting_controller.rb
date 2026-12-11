class ReportingController < ApplicationController
  before_action :require_hub

  def show
    # La porte est celle de la page du projet (`readable_in_hub`, #1170) : pas de
    # projet secret, tout membre du hub lit le reporting — c'est ce qui permet à
    # un designer freelance d'y voir tous les intervenants, recettes et dépenses
    # depuis « Mes heures ». Restent fermés la corbeille, les gabarits et les
    # sessions Academy dont on n'est pas (décision du 2026-10-05) : les recettes
    # d'inscription ne se lisaient jusqu'ici qu'en devinant l'URL.
    @project = Project.readable_in_hub(Current.user, current_hub).find(params[:id])
    # Le reporting d'un projet est son onglet React (heures, finances, rapport d'un projet de design, « Saisir du
    # temps » qui ouvre « Mes heures » réglé sur ce projet). Jamais une session Academy (ses écrans sont ceux de la
    # lentille), ni la prise d'identité, ni `?ancienne=1`. La garde ci-dessus a tranché : un autre hub est un 404.
    return if params[:ancienne].blank? && !impersonating? && !@project.academy? && redirige_vers_react(id: @project.id)

    @timesheets = @project.recordings.where(recordable_type: "Timesheet").active.preload(:recordable).order(created_at: :desc)
    sheets = @timesheets.map(&:recordable)
    @total_hours = sheets.sum { |t| t.hours.to_f }
    @billable_hours = sheets.select(&:billable).sum { |t| t.hours.to_f }
    @volunteer_hours = @total_hours - @billable_hours
    # ISC-1239 (#1242) — les heures qui DÉPASSENT le forfait du client sortent en
    # total séparé, sans quitter `@billable_hours` : elles sont facturables, le
    # drapeau dit seulement qu'elles dépassent ce qui a été acheté.
    @beyond_package_hours = sheets.select(&:beyond_package).sum { |t| t.hours.to_f }
    @within_package_hours = @billable_hours - @beyond_package_hours
    # 3.4 — les finances du projet lisent l'INTERNE (Administratio) : mêmes
    # conventions que le rapport hub (HT, allocations). Le stub AccountingClient
    # est mort avec le satellite qu'il attendait.
    @finances = Reports::ProjectFinances.totals(@project)
    # ISC-1534/1535 (Phase 16) — un projet de design raconte son argent et son
    # temps en entier : offre → facturé → encaissé, dépenses ventilées, puis
    # facturable / hors forfait / Semos par personne, par phase, par mois.
    if @project.design?
      @design_report = Financio::ProjectReport.new(@project)
      # L'offre acceptée vient de la carte du Designer, lue en arrière-plan :
      # une lecture périmée en redemande une, jamais pendant le rendu.
      @project.tools.where(kind: "designer_map", enabled: true).each { _1.refresh_designer_card_later if _1.designer_card_stale? }
    end

    if @project.academy?
      @participants = @project.recordings.where(recordable_type: "Participant").active.preload(:recordable).map(&:recordable)
      @categories = @project.recordings.where(recordable_type: "ParticipantCategory").active.preload(:recordable).map(&:recordable)
      @participants_count = @participants.size
      @revenue_cents = Payment.where(participant_id: @participants.map(&:id), status: "paid").sum(:amount_cents)
      # Epic #355 (P4) — adhésions ASBL nées de cette activité (opt-in au 1er paiement) :
      # N × 1 €, réputé prélevé hors TVA sur les inscriptions (pas de refonte TVA v1).
      @memberships_count = MembershipFee.where(participant_id: @participants.map(&:id),
        source: "offered_activity", status: "paid").count
    end
  end
end
