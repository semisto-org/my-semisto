class NotificationsSilencesController < ApplicationController
  before_action :require_hub

  # « Chut… », le silence global (ISC-197). #794 — il MET EN PAUSE les alertes ; il
  # ne jette plus rien. `Recording#notify!` crée la notification quoi qu'il arrive
  # et coupe le push ; `Notification#diffuser_arrivee` coupe la mise en avant.
  def create
    Current.user.silence_notifications!
    repondre t("flash.notifications.silenced")
  end

  # Lever le silence — et rattraper ce qui est arrivé pendant. #794 : les onglets
  # restés ouverts n'ont rien reçu pendant la pause, leur sidebar est en retard.
  # Celui d'où part la requête se re-rend par la redirection ; les autres sont
  # rattrapés ici, hub par hub — la sidebar est hub-scopée, son flux aussi.
  def destroy
    Current.user.unsilence_notifications!
    rattraper_les_onglets
    repondre t("flash.notifications.unsilenced")
  end

  private

  # ISC-1353 (#1274) — LE PIED SE REMPLACE, la page ne se rejoue pas.
  #
  # Depuis la sidebar, basculer « Chut… » ne change qu'une chose à l'écran : les
  # deux libellés du pied. Le rechargement qu'il coûtait refermait le panneau et
  # faisait perdre l'endroit où l'on était. Le marqueur est explicite et posé par
  # l'appelant : l'écran « Compte & réglages » poste le même geste et compte, lui,
  # sur sa redirection — un flux visant `notif_footer` n'y trouverait rien.
  def repondre(message)
    return redirect_back(fallback_location: notifications_path, notice: message) unless params[:depuis] == "sidebar"

    respond_to do |format|
      format.turbo_stream do
        # `flash.now` et non `flash` : le message est SERVI avec cette réponse,
        # il n'a pas de requête suivante à attendre. Posé en `flash`, il se
        # rejouerait sur la prochaine page visitée, des minutes plus tard.
        flash.now[:notice] = message
        render "notifications_silences/bascule"
      end
      format.html { redirect_back fallback_location: notifications_path, notice: message }
    end
  end

  def rattraper_les_onglets
    Current.user.memberships.includes(:hub).each do |membership|
      Notification.broadcast_new_for_you_to(Current.user, membership.hub)
      Notification.broadcast_count_to(Current.user, membership.hub)
    end
  end
end
