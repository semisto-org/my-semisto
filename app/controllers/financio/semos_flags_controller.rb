# ISC-1610 (epic #826, D7, P55) — la relecture de ce que le contrôle nocturne
# des Semos a retenu, par le groupe de pilotage (le droit Finances du hub) :
#   valider — la ligne est créditée la nuit suivante ;
#   écarter — elle ne l'est pas, avec un mot que la personne reçoit par email.
# Un signalement se relit une fois ; une ligne écartée peut encore être validée
# (on a parlé avec la personne, elle avait raison).
class Financio::SemosFlagsController < Financio::BaseController
  before_action :load_flag

  def clear
    return refuse(t("semos.flags.errors.not_pending")) unless @flag.status.in?(%w[pending rejected])
    @flag.clear!(by: Current.user)
    @flag.notify_reviewed_later
    redirect_to financio_semos_path(anchor: "semos-flags"), notice: t("financio.semos.flags.cleared")
  end

  def reject
    return refuse(t("semos.flags.errors.not_pending")) unless @flag.pending?
    return refuse(t("semos.flags.errors.note_required")) if params[:note].to_s.squish.blank?
    @flag.reject!(by: Current.user, note: params[:note])
    @flag.notify_reviewed_later
    redirect_to financio_semos_path(anchor: "semos-flags"), notice: t("financio.semos.flags.rejected")
  end

  private

  def load_flag
    @flag = SemosFlag.where(hub_id: current_hub.id).where.not(kind: "chain_broken").find(params[:id])
  end

  def refuse(message)
    redirect_to financio_semos_path(anchor: "semos-flags"), alert: message.upcase_first
  end
end
