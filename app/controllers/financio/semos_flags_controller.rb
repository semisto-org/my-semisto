# ISC-1610 (epic #826, D7, P55) — la relecture de ce que le contrôle nocturne
# des Semos a retenu, par le groupe de pilotage (le droit Finances du hub) :
#   valider — la ligne est créditée la nuit suivante ;
#   écarter — elle ne l'est pas, avec un mot que la personne reçoit par email.
# Un signalement se relit une fois ; une ligne écartée peut encore être validée
# (on a parlé avec la personne, elle avait raison). Personne ne relit ses
# propres heures (`SemosFlag#own_for?`) : 403 et le message, rien ne change.
# Pas de renvoi vers l'écran avec un message flash : l'écran est en v2 et ne
# lirait pas le flash, le refus passerait inaperçu.
class Financio::SemosFlagsController < Financio::BaseController
  before_action :load_flag
  rescue_from SemosFlag::OwnFlag do |e|
    render plain: e.message, status: :forbidden
  end

  # Le statut se relit sous verrou : deux relectures simultanées ne passent
  # pas toutes les deux.
  def clear
    decided = @flag.with_lock do
      next false unless @flag.status.in?(%w[pending rejected])
      @flag.clear!(by: Current.user)
      true
    end
    return refuse(t("semos.flags.errors.not_pending")) unless decided
    @flag.notify_reviewed_later
    redirect_to financio_semos_path(anchor: "semos-flags"), notice: t("financio.semos.flags.cleared")
  end

  # Le mot est une chaîne non vide : un objet n'est ni enregistré ni envoyé.
  def reject
    note = params[:note]
    outcome = @flag.with_lock do
      next :conflict unless @flag.pending?
      next :note_required unless note.is_a?(String) && note.squish.present?
      @flag.reject!(by: Current.user, note: note)
      :rejected
    end
    return refuse(t("semos.flags.errors.not_pending")) if outcome == :conflict
    return refuse(t("semos.flags.errors.note_required")) if outcome == :note_required
    @flag.notify_reviewed_later
    redirect_to financio_semos_path(anchor: "semos-flags"), notice: t("financio.semos.flags.rejected")
  end

  private

  def load_flag
    @flag = SemosFlag.where(hub_id: current_hub.id).where.not(kind: "chain_broken").find(params[:id])
    @flag.ensure_reviewable_by!(Current.user)
  end

  def refuse(message)
    redirect_to financio_semos_path(anchor: "semos-flags"), alert: message.upcase_first
  end
end
