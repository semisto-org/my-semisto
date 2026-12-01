# Une échéance de l'échéancier : la cocher « payée » quand l'argent est arrivé
# hors de Terranova, ou défaire ce clic.
class PaymentInstallmentsController < ApplicationController
  before_action :require_hub
  before_action :load_installment

  def mark_paid
    @installment.mark_paid!
    back notice: t("echeancier.flash.marked_paid", label: @installment.label)
  rescue PaymentInstallment::NotMarkable => e
    back alert: e.message
  end

  def unmark_paid
    @installment.unmark_paid!
    back notice: t("echeancier.flash.unmarked", label: @installment.label)
  rescue PaymentInstallment::NotMarkable => e
    back alert: e.message
  end

  private

  # L'échéance n'est trouvée qu'au travers d'une inscription VISIBLE : un id
  # d'une autre formation, ou d'un autre hub, tombe en 404.
  def load_installment
    installment = PaymentInstallment.find(params[:id])
    participant_rec = installment.payment_plan.participant.recording
    raise ActiveRecord::RecordNotFound if participant_rec.nil?

    @recording = visible_recording!("Participant", participant_rec.id)
    exiger_ecriture!(@recording.bucket)
    @installment = installment
  end

  def back(**flash)
    redirect_back fallback_location: participant_list_path(@recording.parent), **flash
  end
end
