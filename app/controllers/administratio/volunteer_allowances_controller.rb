# Administratio — enregistrer ou retirer un DÉFRAIEMENT FORFAITAIRE de volontaire
# (priorité 8), depuis l'écran Volontaires. Réservé aux admins du hub, comme le
# paiement des notes km. Les plafonds sont tenus par `VolunteerAllowance`.
class Administratio::VolunteerAllowancesController < Administratio::BaseController
  before_action :require_hub_admin!

  def create
    allowance = current_hub.volunteer_allowances.new(allowance_params.merge(created_by: Current.user))
    if allowance.save
      redirect_to administratio_volunteers_path(exercice: allowance.on.year), notice: t("administratio.volunteers.allowance.created")
    else
      redirect_to administratio_volunteers_path, alert: allowance.errors.full_messages.to_sentence
    end
  end

  def destroy
    allowance = current_hub.volunteer_allowances.find(params[:id])
    if allowance.destroy
      redirect_to administratio_volunteers_path, notice: t("administratio.volunteers.allowance.deleted")
    else
      redirect_to administratio_volunteers_path, alert: allowance.errors.full_messages.to_sentence
    end
  end

  private

  def require_hub_admin!
    redirect_to administratio_volunteers_path, alert: t("flash.tenancy.admins_only") unless current_membership&.admin?
  end

  # La personne : un membre du hub (résolu dans le hub) ou un nom libre.
  def allowance_params
    permitted = params.require(:volunteer_allowance).permit(:user_id, :volunteer_name, :volunteer_email, :on, :days,
                                                            :amount_euros, :special_category, :purpose, :structure_id)
    permitted[:user_id] = current_hub.users.find_by(id: permitted[:user_id])&.id if permitted[:user_id].present?
    permitted[:structure_id] = current_hub.structures.find_by(id: permitted[:structure_id])&.id if permitted[:structure_id].present?
    permitted
  end
end
