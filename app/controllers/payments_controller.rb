class PaymentsController < ApplicationController
  before_action :require_hub

  def create
    participant = visible_recording!("Participant", params[:participant_recording_id]).recordable
    p = params.require(:payment).permit(:amount_euros, :status, :kind)
    status = p[:status].presence || "paid"
    participant.payments.create!(
      amount_cents: (p[:amount_euros].to_f * 100).round,
      status: status, kind: p[:kind].presence || "full",
      paid_at: status == "paid" ? Time.current : nil
    )
    redirect_back fallback_location: root_path
  end
end
