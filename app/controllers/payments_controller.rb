class PaymentsController < ApplicationController
  before_action :require_hub

  def create
    participant = visible_recording!("Participant", params[:participant_recording_id]).recordable
    p = params.require(:payment).permit(:amount_euros, :status, :kind)
    status = Payment::ENTRY_STATUSES.include?(p[:status]) ? p[:status] : "paid"
    # Un paiement « en attente » est un lien de plus : même garde que le solde,
    # sous le verrou du participant (deux envois simultanés se suivent).
    blocker = participant.with_lock do
      participant.payments.reset
      blocked = status == "pending" && participant.balance_payment_blocker
      next blocked if blocked

      participant.payments.create!(
        amount_cents: (p[:amount_euros].to_f * 100).round,
        status: status, kind: p[:kind].presence || "full",
        paid_at: status == "paid" ? Time.current : nil
      )
      nil
    end
    return redirect_back fallback_location: root_path, alert: t("academio.payments.errors.#{blocker}") if blocker

    redirect_back fallback_location: root_path
  rescue ActiveRecord::RecordInvalid => e
    # Un montant nul ou un genre inconnu (validation du modèle) : on le dit
    # au lieu d'une page d'erreur.
    redirect_back fallback_location: root_path, alert: e.record.errors.full_messages.to_sentence
  end
end
