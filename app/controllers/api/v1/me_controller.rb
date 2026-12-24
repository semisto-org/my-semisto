module Api
  module V1
    # ISC-378 — « qu'est-ce que j'ai le droit de faire ici ». La commande
    # `terranova me` (et `auth status`) lit tout ici en un appel : identité,
    # hubs et rôle par hub, grants d'interface, et les scopes EFFECTIFS du
    # jeton courant (portés ∩ droits réels — la matière d'ISC-372).
    class MeController < BaseController
      CHEMINS = Rails.application.routes.url_helpers

      # v2 : la session du portail (membre, parfois sans `User`) lit CE point pour
      # savoir qui elle est et ce que l'app lui ouvre. Seul contrôleur dont la
      # réponse change de forme : voir `show_member_session`.
      serves_member_session!

      def show
        return show_member_session if member_session?

        user = Current.user
        render json: {
          me: {
            id: user.id,
            # #1063 (ISC-968 c) — `name` reste le NOM COMPLET. `display_name` rend
            # désormais le prénom : le brancher ici ferait lire « Michael » à
            # terranova-cli et à tout script existant là où il lisait « Michael
            # Brasseur », sans qu'aucune requête n'échoue. Les deux moitiés sont
            # AJOUTÉES à côté, elles ne remplacent rien.
            name: user.full_name,
            first_name: user.first_name,
            last_name: user.last_name,
            email: user.email_address,
            secondary_emails: user.member ? user.member.secondary_emails.confirmed.pluck(:email) : [], # 2026-10-21
            session_kind: "team",
            kind: user.kind,
            current_hub: { id: Current.hub.id, name: Current.hub.name },
            hubs: user.memberships.includes(:hub).map { |m|
              { id: m.hub_id, name: m.hub.name, role: m.role, default: m.hub_id == current_api_token.hub_id }
            },
            # Comme l'interrupteur « Membre / Hub » de la v1 (`Cadre::Navigation#interrupteur?`) :
            # l'entrée « Espace membre » n'apparaît qu'à qui a une porte sur le portail.
            espace_membre: user.member&.portal_reachable? == true,
            # Les entrées « Annuaire » et « Marketplace » du menu : réservées aux membres de l'association,
            # comme leurs API (403 `not_a_member` sinon).
            asbl_member: user.member&.asbl_member? == true,
            # The « Pépinière » entry: members whose membership is paid (403 `not_in_good_standing` otherwise).
            membership_in_order: user.member&.membership_in_order? == true,
            # Membre actif du hub courant : le menu ne montre Agenda, Projets, Bibliothèque, Tâches,
            # Playbook et Outils qu'à ces personnes (la porte de la Bibliothèque, `Bibliotheque.membre_actif?`).
            active_member: Bibliotheque.membre_actif?(user, Current.hub),
            # L'entrée « Espace formateur » du menu de la v1 (`academy_trainer_only`,
            # `members_only`) : membre de l'association (ou prise d'identité) qui
            # anime une activité Academy (`MySemisto::TrainerActivities`).
            espace_formateur: espace_formateur?(user.member),
            # L'entrée « Semisto Experience » (v1 `trainer_only`) : formateur·rice Experience invité·e.
            espace_experience: espace_membre_ouvert?(user.member) && ExperienceTrainer.for_member(user.member).exists?,
            grants: InterfaceGrant.where(user: user).where(hub: [ Current.hub, nil ]).pluck(:interface).sort,
            # v2 : l'entrée « Prendre l'identité » de l'app (v1 : menu de saut, superadmins seuls).
            superadmin: user.superadmin?,
            # v2 : l'entrée « Rapports » du hub, aperçu réservé aux mêmes comptes que le menu v1.
            apercu_rapports: user.preview_screens?,
            # ISC-239 : le bandeau permanent de l'app : pour QUI l'on agit, dans quel
            # hub, et s'il est replié (même état de session que la v1, ISC-1364).
            impersonation: impersonation_json,
            # #894, la teinte de fond PERSONNELLE : la clé choisie (nil : le fond par défaut), sa couleur, et
            # la palette fermée (clé, nom, couleur) que propose la goutte de l'écran Projets.
            teinte: user.background_tint,
            teinte_couleur: user.background_tint_color,
            teintes: User::BACKGROUND_TINTS.map { |cle, couleur| { cle: cle, nom: I18n.t("ui.teintes.#{cle}"), couleur: couleur } },
            # Photo déposée (Compte) pour My Bar / la rail ; null → initiales.
            avatar_url: user_avatar_url(user),
            token: {
              name: current_api_token.name,
              hub_id: current_api_token.hub_id,
              scopes_carried: Array(current_api_token.scopes).sort,
              effective_scopes: current_api_token.effective_scopes(Current.hub).sort
            }
          }
        }
      end

      private

      # La session du portail : l'identité de la FICHE, aucun hub d'équipe, aucun
      # grant, aucune lentille. `session_kind: "member_only"` est ce qui fait
      # cacher à l'app tous ses menus d'équipe ; la sécurité, elle, est au
      # serveur (`member_session_only`), jamais dans ce drapeau.
      def show_member_session
        member = Current.member
        ouvert = impersonating? || member.asbl_member?
        render json: {
          me: {
            id: member.id,
            session_kind: "member_only",
            name: member.display_name,
            first_name: member.first_name,
            last_name: member.last_name,
            email: member.email,
            secondary_emails: member.secondary_emails.confirmed.pluck(:email),
            kind: "member",
            current_hub: Current.hub && { id: Current.hub.id, name: Current.hub.name },
            hubs: [],
            grants: [],
            espace_membre: true,
            asbl_member: member.asbl_member?,
            membership_in_order: member.membership_in_order?,
            active_member: false,
            espace_formateur: ouvert && MySemisto::TrainerActivities.for(member).any?,
            espace_experience: ouvert && ExperienceTrainer.for_member(member).exists?,
            superadmin: false,
            apercu_rapports: false,
            # Pas de bandeau d'équipe (aucune `ImpersonationSession`) : une prise
            # d'identité du portail se lit seule, et se quitte en se déconnectant.
            impersonation: nil,
            portal_impersonation: impersonating?,
            avatar_url: member_avatar_url(member),
            token: { name: current_api_token.name, hub_id: nil, scopes_carried: [], effective_scopes: [] }
          }
        }
      end

      def user_avatar_url(u)
        return nil unless u.avatar.attached?
        return CHEMINS.rails_blob_path(u.avatar, only_path: true) unless u.avatar.variable?

        CHEMINS.rails_representation_path(u.avatar_variant, only_path: true)
      end

      def member_avatar_url(member)
        return nil unless member.avatar_image.attached?

        CHEMINS.rails_blob_path(member.avatar_image, only_path: true)
      end

      def impersonation_json
        imp = Current.impersonation
        return nil unless imp
        {
          target_name: imp.target_user.display_name,
          hub_name: imp.hub.name,
          collapsed: request.session[:impersonation_banner_collapsed].present?
        }
      end

      def espace_formateur?(member)
        espace_membre_ouvert?(member) && MySemisto::TrainerActivities.for(member).any?
      end

      # Les entrées `members_only` du menu de la v1 : membre de l'association, ou prise d'identité.
      def espace_membre_ouvert?(member)
        member&.portal_reachable? == true && (Current.impersonation.present? || member.asbl_member?)
      end
    end
  end
end
