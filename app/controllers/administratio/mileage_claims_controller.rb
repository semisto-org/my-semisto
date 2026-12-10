# Administratio — les NOTES DE FRAIS KILOMÉTRIQUES du hub (#372, remplace la DB
# Notion + le formulaire Tally). Un membre ne voit QUE les siennes ; un admin du
# hub voit tout, décide (approuver / refuser) et marque payée.
#
# #749 — on ne SOUMET plus de note à la main. Les kilomètres se saisissent sur le
# timesheet, et `MileageClaimsGenerationJob` en fait le 1er du mois une note déjà
# approuvée avec sa dépense « prête au paiement ». `new`/`create` ont donc
# disparu ; tout le reste — lecture, décision, paiement, historique — sert encore,
# ne serait-ce que pour les notes soumises AVANT la bascule, qui restent
# décidables et payables.
#
# Isolation : toute lecture passe par `current_hub.mileage_claims` (ISC-204), et le
# filtre demandeur s'applique AVANT le `find` — une note d'un autre membre est donc
# introuvable (404), pas juste masquée.
#
# 2026-11-01 (Michael) — tableau « façon Airtable » : colonnes choisies par
# personne, sans pagination, totaux en pied. Une note s'ouvre dans le panneau
# latéral et s'y corrige (Administratio::DrawerEditing) ; la période, le trajet
# et les kilomètres se corrigent aussi depuis leur cellule (`champ`).
class Administratio::MileageClaimsController < Administratio::BaseController
  include Administratio::DrawerEditing

  CHAMPS_EN_LIGNE = %w[period journey kilometers].freeze

  before_action :set_claim, only: %i[show edit update destroy approve reject pay mark_paid champ]
  before_action :require_editor!, only: %i[edit update]
  before_action :require_decider!, only: %i[approve reject]
  before_action :require_hub_admin!, only: %i[pay mark_paid]

  def index
    @status = params[:status].presence
    # La liste est l'écran React (`/app/administratif/frais-km`) : mêmes onglets de statut, même exercice (celui
    # que la barre retient), même note ouverte dans le tiroir. Le statut est un statut connu, la note une note
    # que CETTE personne voit (un membre n'ouvre pas celle d'un autre) ; rien d'autre ne voyage.
    return if redirige_vers_react(status: (@status if MileageClaim::STATUSES.include?(@status)),
                                  piece: (visible_claims.find_by(id: params[:piece])&.id if params[:piece].present?),
                                  exercice: exercice_annee || Administratio::Exercice::TOUS)

    # 2026-10-22 — l'exercice de la barre. La période d'une note est un texte
    # libre (« 01-03/2026 ») : on la range à sa date de création.
    claims = visible_claims
    if (periode = exercice_periode)
      claims = claims.where(created_at: periode.first.beginning_of_day..periode.last.end_of_day)
    end
    scope = claims.with_status(@status)
    @claims = scope.recent.includes(:user, :expense)
    @counts_by_status = claims.group(:status).count
    @count_all = @counts_by_status.values.sum
    @total_count = scope.count
    @total_cents = scope.sum(:amount_cents)
    @total_kilometers = scope.sum(:kilometers)
    @piece = visible_claims.find_by(id: params[:piece]) if params[:piece].present?
  end

  # La période, le trajet ou les kilomètres, depuis leur cellule. Mêmes règles
  # que la fiche : l'auteur tant que la note est à valider, ou un admin ; une
  # note liée à sa dépense garde ses kilomètres.
  def champ
    field = params[:field].to_s
    return head :unprocessable_entity unless CHAMPS_EN_LIGNE.include?(field)
    message = if !@claim.editable_by?(Current.user) then t("administratio.mileage_claims.tableau.figee")
    elsif field == "kilometers" && @claim.amount_locked? then t("administratio.mileage_claims.amount_locked_hint")
    elsif field == "journey" && @claim.journey.to_s.include?("\n") then t("administratio.mileage_claims.tableau.trajet_fiche")
    end
    valeur = field == "kilometers" ? params[:value] : params[:value].to_s.strip
    if message.nil? && !@claim.update(MileageClaimEdit.attributes(ActionController::Parameters.new(field => valeur), @claim))
      message = "#{t("administratio.liste.en_ligne.champs.#{field}")} : #{@claim.errors.messages_for(field.to_sym).to_sentence.presence || @claim.errors.full_messages.to_sentence}"
      @claim.reload
    end
    erreur = ({ field: field, message: message, valeur: params[:value] } if message)
    flux = [ turbo_stream.replace(helpers.dom_id(@claim, :rangee), partial: "rangee",
                                  locals: { claim: @claim, courante: params[:courante].present?, enregistre: (field unless erreur), erreur: erreur }) ]
    flux << turbo_stream.update("liste-annonce", t("administratio.liste.en_ligne.enregistre")) unless erreur
    render turbo_stream: flux, status: (erreur ? :unprocessable_entity : :ok)
  end

  # La fiche d'une note est le tiroir React (`?piece=<id>`) ; le panneau (Turbo Frame) reste servi.
  def show
    redirige_vers_react(id: @claim.id) unless turbo_frame_request?
  end

  # « Modifier » est le geste « Corriger » du tiroir React (la garde `require_editor!` a déjà tranché) ;
  # le panneau (Turbo Frame) reste servi.
  def edit
    redirige_vers_react(id: @claim.id) unless turbo_frame_request?
  end

  def update
    if @claim.update(MileageClaimEdit.attributes(params.require(:mileage_claim), @claim))
      return render_drawer_saved(@claim, "administratio/mileage_claims/show") if drawer_request?
      redirect_to administratio_mileage_claim_path(@claim), notice: t("flash.administratio_mileage_claims.updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    # L'auteur retire sa note à valider ; un admin supprime une note sans dépense
    # liée (`MileageClaim#deletable_by?`).
    unless @claim.deletable_by?(Current.user)
      return redirect_to administratio_mileage_claims_path, alert: t("flash.administratio_mileage_claims.undeletable")
    end

    @claim.deletion_reason = params[:deletion_reason]
    if @claim.destroy
      redirect_to administratio_mileage_claims_path, notice: t("flash.administratio_mileage_claims.deleted")
    else
      redirect_to administratio_mileage_claim_path(@claim),
                  alert: @claim.errors.full_messages.to_sentence.presence || t("flash.administratio_mileage_claims.undeletable")
    end
  end

  def approve
    @claim.approve!(by: Current.user)
    redirect_to administratio_mileage_claim_path(@claim), notice: t("flash.administratio_mileage_claims.approved")
  end

  def reject
    @claim.reject!(by: Current.user, reason: params[:decision_reason])
    redirect_to administratio_mileage_claim_path(@claim), notice: t("flash.administratio_mileage_claims.rejected")
  end

  # « Marquer payée » est le geste du tiroir React (la garde `require_hub_admin!` a déjà tranché).
  def pay
    return redirect_to administratio_mileage_claim_path(@claim), alert: t("flash.administratio_mileage_claims.not_payable") unless @claim.approved?

    redirige_vers_react(id: @claim.id)
  end

  def mark_paid
    return redirect_to administratio_mileage_claim_path(@claim), alert: t("flash.administratio_mileage_claims.not_payable") unless @claim.approved?

    @claim.mark_paid!(on: parsed_paid_on)
    redirect_to administratio_mileage_claim_path(@claim), notice: t("flash.administratio_mileage_claims.paid")
  end

  private

  def hub_admin? = current_membership&.admin?

  # Un admin du hub voit toutes les notes ; un membre uniquement les siennes
  # (règle au modèle, partagée avec l'API).
  def visible_claims = MileageClaim.visible_to(Current.user, current_hub)
  helper_method :hub_admin?

  def set_claim = @claim = visible_claims.find(params[:id])

  def rangee_locals(claim) = { claim: claim }

  def require_decider!
    return if @claim.decidable_by?(Current.user)
    redirect_to administratio_mileage_claim_path(@claim), alert: t("flash.administratio_mileage_claims.not_decidable")
  end

  def require_editor!
    return if @claim.editable_by?(Current.user)
    redirect_to administratio_mileage_claim_path(@claim), alert: t("flash.administratio_mileage_claims.not_editable")
  end

  def require_hub_admin!
    redirect_to administratio_mileage_claims_path, alert: t("flash.tenancy.admins_only") unless hub_admin?
  end

  def parsed_paid_on
    Date.parse(params[:paid_on].to_s)
  rescue ArgumentError, TypeError
    Date.current
  end
end
