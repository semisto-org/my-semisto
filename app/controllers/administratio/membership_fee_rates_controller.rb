# Administratio — le BARÈME des cotisations du hub (Epic #355, P2) : liste des périodes
# tarifaires par type d'adhésion, ajout d'une période (typiquement future). La garde
# « une période commencée ne se supprime pas » vit dans le MODÈLE (before_destroy).
class Administratio::MembershipFeeRatesController < Administratio::BaseController
  # #405 — le barème est propre à une STRUCTURE : le formulaire la propose et la
  # liste la rappelle (dès que le hub en tient plusieurs).
  before_action :set_structure_filter, only: %i[index new create]

  def index
    @rates = current_hub.membership_fee_rates.includes(:structure).order(valid_from: :desc, membership_type: :asc)
  end

  def new
    @rate = current_hub.membership_fee_rates.new(membership_type: "adherent", valid_from: Date.current.beginning_of_year.next_year)
  end

  def create
    current_hub.membership_fee_rates.create!(rate_params.merge(amount_cents: euros_to_cents(params.dig(:membership_fee_rate, :amount_euros))))
    redirect_to administratio_membership_fee_rates_path, notice: t("flash.administratio_membership_fee_rates.created")
  rescue ActiveRecord::RecordInvalid => e
    @rate = e.record
    render :new, status: :unprocessable_entity
  end

  def destroy
    rate = current_hub.membership_fee_rates.find(params[:id])
    if rate.destroy
      redirect_to administratio_membership_fee_rates_path, notice: t("flash.administratio_membership_fee_rates.deleted")
    else
      redirect_to administratio_membership_fee_rates_path, alert: t("flash.administratio_membership_fee_rates.undeletable")
    end
  end

  private

  def rate_params
    # `structure_id` : appartenance au hub validée par le modèle (ISC-204).
    params.require(:membership_fee_rate).permit(:membership_type, :valid_from, :valid_until, :structure_id)
  end

  def euros_to_cents(euros)
    (euros.to_s.tr(",", ".").to_d * 100).to_i
  rescue ArgumentError
    0
  end
end
