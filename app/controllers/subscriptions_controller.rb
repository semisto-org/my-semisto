class SubscriptionsController < ApplicationController
  before_action :require_hub

  # #740 — abonner quelqu'un. SANS `user_id`, c'est le geste historique : on
  # bascule SA propre souscription (la cloche, ISC-148). AVEC `user_id`, c'est
  # « Ajouter/retirer des personnes… » du bloc d'abonnés — l'administrateur du
  # geste est TOUT membre du projet, comme chez eux.
  #
  # La pièce est fermée à qui peut VOIR le recording (`mentionable_users` : tout
  # le hub sur un projet `all_access`, ses membres sur un `invite_only`).
  # Abonner quelqu'un du dehors lui promettrait des notifications vers une page
  # qu'il ne peut pas ouvrir — et lui apprendrait que le projet existe.
  def create
    # #1170 (ISC-1072) — s'abonner écrit sur le projet : `Subscription` inclut
    # `ProjectWriteGuarded`, le refus est un 403 et non un 404.
    recording = openable_recordings.find(params[:recording_id])
    cible = resolve_target(recording)
    return head :forbidden unless cible

    recording.toggle_subscription!(cible)
    redirect_back fallback_location: root_path
  end

  # ISC-196 — "Stop notifications" on a thread reuses the Subscription spine:
  # deleting the subscription unsubscribes the current user. :id is the recording id.
  #
  # #740 — `user_id` étend le même geste à un TIERS, sous la même garde que
  # `create` : retirer quelqu'un du fil est le pendant exact de l'y ajouter.
  def destroy
    recording = openable_recordings.find(params[:id])
    cible = resolve_target(recording)
    return head :forbidden unless cible
    # Meeting circle (participants ∪ organizers) stays notified of comments.
    return head :forbidden if recording.always_notified?(cible)

    recording.subscriptions.where(user: cible).destroy_all
    return redirect_back(fallback_location: root_path) if params[:user_id].present?

    # ISC-1353 (#1274) — « Stop notifications » depuis le ••• d'une ligne de la
    # sidebar ne recharge plus la page : la ligne RESTE (ce qu'on a reçu, on l'a
    # reçu) et porte la confirmation, là où le geste a eu lieu.
    # `notification_id` est l'adresse de cette confirmation, et il n'est posé que
    # par la ligne de la sidebar : la cloche d'une page d'enregistrement passe
    # par le même contrôleur et garde, elle, sa redirection — un flux visant des
    # cibles de sidebar n'y trouverait rien.
    @notification_id = params[:notification_id].presence
    @confirmation = t("flash.subscriptions.stopped")
    return redirect_back(fallback_location: notifications_path, notice: @confirmation) unless @notification_id

    respond_to do |format|
      format.turbo_stream { render :destroy }
      format.html { redirect_back fallback_location: notifications_path, notice: @confirmation }
    end
  end

  private

  # Qui ce geste vise. Sans `user_id` : soi-même, toujours permis (on règle ses
  # propres notifications). Avec : la personne nommée, à condition qu'elle
  # puisse voir la chose — `nil` sinon, et l'appelant répond 403.
  def resolve_target(recording)
    return Current.user if params[:user_id].blank?

    recording.bucket.mentionable_users.find_by(id: params[:user_id])
  end
end
