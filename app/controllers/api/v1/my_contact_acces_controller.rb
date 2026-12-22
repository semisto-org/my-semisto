module Api
  module V1
    # v2 (C4) : l'onglet Accès de la fiche d'un contact (`/app/contacts/:id?onglet=acces`).
    #
    #   GET    /my/contacts/:id/acces                       l'état (`ContactAcces`)
    #   POST   /my/contacts/:id/acces/hub                   l'activer dans le hub (`HubInvitation#inviter!`)
    #   POST   /my/contacts/:id/acces/projets               l'ajouter à un projet actif du hub
    #   DELETE /my/contacts/:id/acces/projets/:project_id   l'en retirer
    #   POST   /my/contacts/:id/acces/prise-identite        ouvrir My Semisto en son nom (ÉCRAN seulement)
    #
    # LA GARDE : la lentille Contacts (scope `contacto` croisé avec le grant) ET
    # admin du hub courant, pour une PERSONNE ; c'est à qui la v1 montrait ces
    # gestes (`contacts/_detail`). Un contact d'un autre hub est un 404.
    #
    # Le reste de l'onglet passe par les gestes déjà dans l'API, chacun par sa
    # méthode du modèle, sans seconde logique : la promotion en membre adhérent
    # (`POST /contacto/contacts/:id/portal_access`, `Contact#promote_to_member!`),
    # les lentilles (`/my/hub/reglages/personnes/:id/lentilles`, liste blanche
    # `InterfaceGrant::GERABLES_DEPUIS_LE_HUB`), le rôle et le départ du hub
    # (`/hub_settings/people/:id`, garde du dernier admin dans `Membership`), le
    # lien de connexion (`/my/hub/reglages/personnes/:id/lien-connexion`).
    class MyContactAccesController < BaseController
      include ImpersonationGestures

      before_action { require_scope!(:contacto) }
      before_action :require_api_admin!
      before_action :set_contact

      def show
        render json: { contact_acces: acces.as_json }
      end

      # Une personne active du hub = une `Membership` du hub. Par le geste
      # d'invitation des Réglages : un compte existant est ajouté au hub sans
      # e-mail ; sans compte, il est créé et reçoit l'invitation (hors période calme).
      def activer
        adresse = acces.adresse_d_invitation
        return render_error("email_required", :unprocessable_content) if adresse.blank?

        resultat = HubInvitation.new(hub: current_hub, by: Current.user)
                                .inviter!([ { first_name: @contact.first_name, last_name: @contact.last_name, email_address: adresse } ])
        render json: { contact_acces: ContactAcces.new(contact: @contact, hub: current_hub, lecteur: Current.user).as_json,
                       invite: resultat.invites.any? }, status: :created
      end

      # Un admin du hub ajoute à n'importe quel projet ACTIF du hub, même sans en
      # être membre : `HubInvitation.affecter!`, l'étape « dans quels projets ? ».
      def ajouter_projet
        user = personne_active!
        return if performed?

        projet = current_hub.projects.active.where(is_template: false).find(params.require(:project_id))
        HubInvitation.affecter!(hub: current_hub, users: [ user ], project_ids: [ projet.id ])
        render json: { contact_acces: acces.as_json }, status: :created
      end

      # Les gardes de `Api::V1::PeopleController#destroy`, dans le même ordre :
      # un projet ne reste jamais sans humain, et un groupe lié qui porte la
      # personne garde son accès. (L'admin du hub peut retirer quelqu'un d'autre.)
      def retirer_projet
        user = personne_active!
        return if performed?

        projet = current_hub.projects.find(params[:project_id])
        membership = projet.project_memberships.find_by(user: user)
        return render_error("not_a_member", :not_found) unless membership
        return render_error("last_member", :unprocessable_content) if projet.last_human_member?(user)

        porteurs = projet.groupes_porteurs(user).pluck(:name)
        return render_error("carried_by_groups", :unprocessable_content, groups: porteurs) if porteurs.any?

        membership.destroy!
        render json: { contact_acces: acces.as_json }
      end

      # `ContactsManageable#impersonate` : un jeton d'impersonation de 5 minutes
      # pour le membre RELIÉ, et un `Event` sur le fil du contact. L'écran ouvre
      # l'adresse rendue dans un nouvel onglet. C'est une porte
      # d'authentification : refusée à un jeton Bearer (403 `screen_only`),
      # comme le lien de connexion.
      #
      # Une personne ACTIVE du hub, ouverte par un superadmin : la prise d'identité
      # d'équipe (`ImpersonationGestures#start_impersonation!`, la même que
      # `Network::ImpersonationsController#create`). Elle bascule les cookies de CE
      # navigateur : l'écran recharge l'app sur `redirect`, au lieu d'un onglet.
      def prise_identite
        return render_error("screen_only", :forbidden) unless @current_api_token.is_a?(SessionApiToken)
        return prise_identite_equipe if acces.prise_identite_equipe_possible?
        return render_error("impersonation_unavailable", :unprocessable_content) unless acces.prise_identite_portail_possible?

        member = @contact.member
        noter_prise_identite(member_id: member.id, contact_id: @contact.id)
        token = MySemisto::Token.generate_impersonation_token(member)
        render json: { mode: "member", url: MySemisto::Routing.verify_url(token: token), expire_dans: MySemisto::Token::IMPERSONATION_TTL.to_i }, status: :created
      end

      private

      def prise_identite_equipe
        imp = start_impersonation!(acces.compte, current_hub)
        noter_prise_identite(user_id: acces.compte.id, contact_id: @contact.id, via: "team")
        message = I18n.t("network.impersonation.started", name: imp.target_user.display_name)
        request.flash[:notice] = message
        render json: { mode: "team", redirect: "/app", message: message }, status: :created
      rescue ImpersonationGestures::ImpersonationEmpilee
        render_error("already_impersonating", :conflict, message: I18n.t("network.impersonation.already_impersonating"))
      end

      def noter_prise_identite(**details)
        recording = @contact.recording || @contact.send(:ensure_recording) || @contact.reload.recording
        recording&.record_event!(actor: Current.user, action: "my_semisto.impersonated", details: details)
      end

      def set_contact
        return if performed?

        @contact = current_hub.contacts.find(params[:id])
        render_error("person_only", :unprocessable_content) unless @contact.person?
      end

      def acces = @acces ||= ContactAcces.new(contact: @contact, hub: current_hub, lecteur: Current.user)

      # Les projets ne s'ouvrent qu'à une personne active du hub.
      def personne_active!
        return acces.compte if acces.adhesion

        render_error("not_in_hub", :unprocessable_content)
        nil
      end
    end
  end
end
