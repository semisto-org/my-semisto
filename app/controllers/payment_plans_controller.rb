# L'échéancier d'une inscription, depuis la ligne du bureau des inscriptions :
# le poser (autant d'échéances qu'on veut), l'envoyer à la personne, le retirer.
# Le retour se fait toujours sur la liste — c'est de là que part le geste.
class PaymentPlansController < ApplicationController
  before_action :require_hub
  before_action :load_participant

  def create
    rows = rows_from(params.require(:payment_plan))
    PaymentPlan.define!(@participant, rows)
    back notice: t("echeancier.flash.saved")
  rescue PaymentPlan::Invalid, ActiveRecord::RecordInvalid => e
    back alert: e.message
  end

  # Envoie l'échéancier convenu à la personne (copie à la coordination).
  def deliver
    plan = @participant.payment_plan
    if plan&.deliver_to_participant!
      back notice: t("echeancier.flash.sent", email: @participant.contact.email)
    else
      back alert: t("echeancier.flash.not_sent")
    end
  end

  def remove
    @participant.payment_plan&.remove!
    back notice: t("echeancier.flash.removed")
  end

  private

  def load_participant
    @recording = visible_recording!("Participant", params[:participant_recording_id])
    exiger_ecriture!(@recording.bucket) # un paiement n'est pas un recording : la garde se demande
    @participant = @recording.recordable
  end

  def rows_from(p)
    return installment_rows(p[:installments]) if p[:installments].present?

    # Ancienne forme : acompte + solde.
    q = p.permit(:deposit_euros, :deposit_due_on, :balance_euros, :balance_due_on)
    [ { label: t("echeancier.labels.deposit"), amount_cents: PaymentPlan.euros_to_cents(q[:deposit_euros]), due_on: q[:deposit_due_on] },
      { label: t("echeancier.labels.balance"), amount_cents: PaymentPlan.euros_to_cents(q[:balance_euros]), due_on: q[:balance_due_on] } ]
  end

  # Les lignes du formulaire, indexées (`installments[0][amount_euros]`) ou en
  # liste — dans l'ordre où elles ont été saisies.
  def installment_rows(raw)
    list = raw.respond_to?(:values) ? raw.values : Array(raw)
    list.map do |row|
      row = row.permit(:amount_euros, :due_on, :label)
      { label: row[:label], amount_cents: PaymentPlan.euros_to_cents(row[:amount_euros]), due_on: row[:due_on] }
    end
  end

  def back(**flash)
    redirect_back fallback_location: participant_list_path(@recording.parent), **flash
  end
end
