module Contacto
  # Issue #29 — Fusion de contacts en double (« Merge people », Basecamp art. 1182).
  # Vit dans Contacto — SEULE surface CRM (décision Michael 2026-07-03) : opération
  # sur des contacts, donc grant-gated (`contacto`) comme le reste de la lentille,
  # via InterfaceController. Flux : choisir un perdant → un gagnant (même hub, même
  # kind) → écran de résumé → Confirmer. Scoping `current_hub` strict : perdant ET
  # gagnant sont résolus depuis `current_hub.contacts` → fusion inter-hubs impossible
  # (un contact d'un autre hub est introuvable). Irréversible.
  #
  # 2026-10-24 (Michael : « je n'ai aucune info qui me permette de savoir quel
  # contact choisir ») — chaque fiche montre son adresse, son téléphone, sa date
  # et ce qu'elle porte ; le choix se filtre par une recherche ; la fiche à
  # conserver propose d'abord les doublons repérés (`ContactDuplicates`).
  class MergesController < InterfaceController
    self.interface_key = "contacto"

    def new
      # La fusion est en React (`/app/contacts/merge`). Le contact choisi se retrouve
      # d'abord dans le hub courant : celui d'un autre hub reste un 404.
      current_hub.contacts.find(params[:contact_id]) if params[:contact_id].present?
      redirects_to_react
    end

    def create
      loser  = current_hub.contacts.find(params[:loser_id])
      # « Une autre fiche » choisie dans la liste l'emporte sur la suggestion cochée.
      winner = current_hub.contacts.find(params[:other_winner_id].presence || params[:winner_id])

      Contact.replayable_transaction { winner.reload.merge_into!(loser.reload, actor: Current.user) }
      redirect_to contacto_contact_path(winner), notice: t("flash.contacts.merged")
    rescue Contact::MergeError => e
      redirect_to contacto_contacts_path, alert: e.message
    end
  end
end
