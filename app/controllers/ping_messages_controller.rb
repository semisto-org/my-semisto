class PingMessagesController < ApplicationController
  before_action :require_hub

  def create
    conversation = find_conversation
    p = message_params
    # `rich_body` (registre chat, 2026-08-17) ET `body` restent acceptés : le
    # composer envoie du riche, Nova et l'API écrivent du texte — le modèle
    # miroite le riche en plain, personne d'autre ne change.
    # La citation est cherchée DANS la conversation (comme `thread_parent`
    # ci-dessous, et comme le salon) : un id d'ailleurs ne cite rien, sinon le
    # texte d'un ping privé s'afficherait ici.
    message = conversation.ping_messages.new(creator: Current.user, body: p[:body], rich_body: p[:rich_body],
                                             reply_to: conversation.ping_messages.find_by(id: p[:reply_to_id].presence))
    # #1444 — répondre dans un fil : la racine est cherchée DANS la conversation.
    if p[:thread_parent_id].present?
      message.thread_parent = conversation.ping_messages.find(p[:thread_parent_id])
      message.also_in_channel = p[:also_in_channel] != "0"
    end
    message.files.attach(p[:files]) if p[:files].present?
    message.voice_note.attach(p[:voice_note]) if p[:voice_note].present? # #110
    # #867 — un message vide ne doit plus produire un 422 MUET.
    #
    # Sentry, 2026-08-24, deux issues qui sont le même incident vu des deux
    # bouts : `TERRANOVA-2026-V` (ActiveRecord::RecordInvalid, « Body doit être
    # rempli ») et `TERRANOVA-2026-B` (« la réponse (422) ne contenait pas le
    # <turbo-frame id="ping_quick_reply"> », 3 utilisateurs). Le `save!` levait,
    # Rails rendait sa page d'erreur, et Turbo — qui attendait SON cadre —
    # jetait la réponse sans rien afficher. L'utilisateur ne voyait RIEN.
    #
    # Les gardes d'écran (bouton inerte, Entrée qui n'envoie plus) ferment la
    # porte ; celle-ci rattrape ce qui passerait quand même — un autre client,
    # une soumission concurrente, un JS non chargé.
    unless message.save
      return render_echec(conversation, message)
    end

    # ISC-61 (art. 1150 « click to open and reply ») — répondre depuis la sidebar
    # ne doit pas éjecter l'utilisateur de la page où il travaille : on revient
    # dans le frame de réponse rapide, pas sur la conversation.
    return redirect_to quick_reply_ping_path(conversation) if params[:from] == "sidebar"

    retour_au_chat ping_path(conversation), messagerie: messagerie_ping_path(conversation)
  end

  # Edit own message (ISC-68). Le formulaire inline du ··· envoie du riche ;
  # un correcteur par l'API peut toujours envoyer du texte.
  def update
    message = find_message
    return head :forbidden unless message.owned_by?(Current.user)
    p = message_params
    message.update!(p[:rich_body].present? ? { rich_body: p[:rich_body] } : { body: p[:body] })
    retour_au_chat ping_path(message.ping_conversation), messagerie: messagerie_ping_path(message.ping_conversation)
  end

  # Delete own message — "gone for everyone" (ISC-68).
  def destroy
    message = find_message
    return head :forbidden unless message.owned_by?(Current.user)
    message.destroy!
    retour_au_chat ping_path(message.ping_conversation), messagerie: messagerie_ping_path(message.ping_conversation)
  end

  # #1445 — l'auteur retire l'aperçu de son lien (voir `campfire_lines#masquer_apercu`).
  def masquer_apercu
    message = find_message
    return head :forbidden unless message.owned_by?(Current.user)

    message.masquer_apercu!
    retour_au_chat ping_path(message.ping_conversation), messagerie: messagerie_ping_path(message.ping_conversation)
  end

  # 🚀 Boost a ping message (ISC-69/183). No length cap (ISC-185), default 🙌.
  def boost
    message = find_message
    message.boost!(booster: Current.user, content: params[:content].to_s.strip.presence || "🙌")
    retour_au_chat ping_path(message.ping_conversation), messagerie: messagerie_ping_path(message.ping_conversation)
  end

  # ISC-186 — remove your OWN ping boost only.
  def remove_boost
    message = find_message
    boost = message.boosts.find(params[:boost_id])
    return head :forbidden unless boost.removable_by?(Current.user)

    boost.destroy!
    retour_au_chat ping_path(message.ping_conversation), messagerie: messagerie_ping_path(message.ping_conversation)
  end

  private

  # #867 — l'échec RENDU, avec le cadre que Turbo attend.
  #
  # Depuis la sidebar, on re-rend le partial de réponse rapide : c'est lui qui
  # porte `<turbo-frame id="ping_quick_reply">`, et sans ce cadre Turbo ignore
  # la réponse en silence. Le message d'erreur voyage par le flash, en français
  # et par l'i18n.
  def render_echec(conversation, message)
    flash.now[:alert] = message.errors.full_messages.to_sentence.presence ||
                        t("flash.ping_messages.empty")

    if params[:from] == "sidebar"
      messages = conversation.ping_messages.dans_le_flux.includes(:creator).with_attached_files
                             .order(created_at: :desc).limit(30).reverse
      return render partial: "pings/quick_reply",
                    locals: { conversation: conversation, messages: messages },
                    status: :unprocessable_entity
    end

    retour_au_chat ping_path(conversation), messagerie: messagerie_ping_path(conversation), alert: flash.now[:alert]
  end

  def find_conversation
    current_hub.ping_conversations.joins(:ping_participants)
               .where(ping_participants: { user_id: Current.user.id }).find(params[:ping_id])
  end

  def find_message
    find_conversation.ping_messages.find(params[:id])
  end

  def message_params
    params.require(:ping_message).permit(:body, :rich_body, :reply_to_id, :thread_parent_id, :also_in_channel, :voice_note, files: [])
  end
end
