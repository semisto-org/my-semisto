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
  # conserver propose d'abord les doublons repérés (`ContactDoublons`).
  class MergesController < InterfaceController
    self.interface_key = "contacto"

    PAR_PAGE = 60

    def new
      # La fusion est en React (`/app/contacts/fusion`). Le contact choisi se retrouve
      # d'abord dans le hub courant : celui d'un autre hub reste un 404.
      current_hub.contacts.find(params[:contact_id]) if params[:contact_id].present?
      return redirige_vers_react

      if params[:contact_id].blank?
        scope = current_hub.contacts.hors_demo
        scope = scope.recherche_complete(params[:q]) if params[:q].present?
        @total = scope.count
        @contacts = scope.tries_par_nom_affiche.limit(PAR_PAGE).to_a
        @liens = ContactDoublons.liens_par_contact(@contacts.map(&:id))
        @groupes_count = ContactDoublons.du_hub(current_hub).size
        return
      end

      @loser = current_hub.contacts.find(params[:contact_id])
      groupe = ContactDoublons.du_hub(current_hub).find { |g| g.fiches.any? { |f| f.contact.id == @loser.id } }
      @suggestions = groupe ? groupe.fiches.map(&:contact).reject { |c| c.id == @loser.id } : []
      # Candidats gagnants : même hub (par construction), même kind, hors le perdant.
      @winners = current_hub.contacts.hors_demo
                            .where(kind: @loser.kind)
                            .where.not(id: [ @loser.id, *@suggestions.map(&:id) ])
                            .tries_par_nom_affiche
      @liens = ContactDoublons.liens_par_contact([ @loser.id, *@suggestions.map(&:id) ])
    end

    def create
      loser  = current_hub.contacts.find(params[:loser_id])
      # « Une autre fiche » choisie dans la liste l'emporte sur la suggestion cochée.
      winner = current_hub.contacts.find(params[:autre_winner_id].presence || params[:winner_id])

      Contact.transaction_rejouable { winner.reload.merge_into!(loser.reload, actor: Current.user) }
      redirect_to contacto_contact_path(winner), notice: t("flash.contacts.merged")
    rescue Contact::MergeError => e
      redirect_to contacto_contacts_path, alert: e.message
    end
  end
end
