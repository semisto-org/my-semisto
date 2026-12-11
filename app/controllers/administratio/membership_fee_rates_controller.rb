# Administratio — le BARÈME des cotisations du hub (Epic #355, P2) : liste des périodes
# tarifaires par type d'adhésion, ajout d'une période (typiquement future). La garde
# « une période commencée ne se supprime pas » vit dans le MODÈLE (before_destroy).
class Administratio::MembershipFeeRatesController < Administratio::BaseController
  # #405 — le barème est propre à une STRUCTURE : le formulaire la propose et la
  # liste la rappelle (dès que le hub en tient plusieurs).
  before_action :set_structure_filter, only: %i[index new create]
  # A17 (sécurité) : une période fixe ce que paieront tous les membres : admins
  # du hub (comme l'API) ; la liste reste lisible par la lentille.
  before_action :require_hub_admin!, only: %i[new create destroy]

  def index
    # Le barème est en React (`/app/administratif/membres/bareme`) : lisible par la
    # lentille, ses gestes (ajouter, retirer) sont ceux de l'API.
    redirige_vers_react
  end

  # « Nouvelle période » ouvre le formulaire de la page React du barème (`?nouvelle=1`), réservé aux admins du hub :
  # la garde `require_hub_admin!` a déjà parlé. Un échec de `create` rend toujours le formulaire v1.
  def new
    return if redirige_vers_react

    @rate = current_hub.membership_fee_rates.new(membership_type: "adherent", valid_from: Date.current.beginning_of_year.next_year)
  end

  def create
    cents = MontantSaisi.cents(params.dig(:membership_fee_rate, :amount_euros))
    if cents.nil?
      @rate = current_hub.membership_fee_rates.new(rate_params)
      @rate.errors.add(:base, t("administratio.membership_fee_rates.montant_illisible"))
      return render :new, status: :unprocessable_entity
    end
    current_hub.membership_fee_rates.create!(rate_params.merge(amount_cents: cents))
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

  def hub_admin? = current_membership&.admin?
  helper_method :hub_admin?

  def require_hub_admin!
    redirect_to administratio_membership_fee_rates_path, alert: t("flash.tenancy.admins_only") unless hub_admin?
  end
end
