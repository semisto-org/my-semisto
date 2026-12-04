class PaymentsController < ApplicationController
  before_action :require_hub

  def create
    participant = visible_recording!("Participant", params[:participant_recording_id]).recordable
    p = params.require(:payment).permit(:amount_euros, :status, :kind)
    status = Payment::ENTRY_STATUSES.include?(p[:status]) ? p[:status] : "paid"
    # Un paiement « en attente » est un lien de plus : même garde que le solde.
    if status == "pending" && (blocker = participant.balance_payment_blocker)
      return redirect_back fallback_location: root_path, alert: t("academio.payments.errors.#{blocker}")
    end
    participant.payments.create!(
      amount_cents: (p[:amount_euros].to_f * 100).round,
      status: status, kind: p[:kind].presence || "full",
      paid_at: status == "paid" ? Time.current : nil
    )
    redirect_back fallback_location: root_path
  rescue ActiveRecord::RecordInvalid => e
    # Un montant nul ou un genre inconnu (validation du modèle) : on le dit
    # au lieu d'une page d'erreur.
    redirect_back fallback_location: root_path, alert: e.record.errors.full_messages.to_sentence
  end
end
