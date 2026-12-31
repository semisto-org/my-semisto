module Api
  module V1
    module Network
      # v2 : « Prendre l'identité d'un utilisateur » (v1 `/network/impersonations`,
      # `Network::ImpersonationsController`), pour l'écran React
      # `/app/network/impersonations`.
      #
      #   GET  /network/impersonations?q=  → sessions en cours, recherche, journal
      #   POST /network/impersonations     → démarre (user_id, hub_id) → { redirect, message }
      #   POST /network/impersonations/member_portal → Espace Membre d'un membre
      #        NON ACTIF (member_id) → { redirect } : l'adresse de connexion du portail
      #
      # Superadmin seulement, scope `network` (garde de `Network::BaseController`).
      # Le démarrage est un geste de l'écran (403 `screen_only` pour un jeton
      # Bearer) : il bascule les cookies de session de CE navigateur, par le même
      # code serveur que la v1 (`ImpersonationGestures#start_impersonation!`). Les
      # refus sont ceux de la v1, écrits une fois sur le modèle
      # (`ImpersonationSession.refus`) ; l'empilement (#892) est un 409.
      class ImpersonationsController < BaseController
        include ImpersonationGestures

        # ISC-1232 : on cherche, et on borne ce qu'on rend.
        RESULTS_MAX = 50
        JOURNAL_MAX = 50

        # Tout est geste d'écran ici, lecture comprise : le journal et la recherche
        # listent les membres de tous les hubs, aucun jeton Bearer n'y accède.
        before_action :require_screen!

        def index
          query = params[:q].to_s.strip
          found = query.present? ? search(query) : []
          portal_found = query.present? ? search_portal_members(query) : []
          stale = ImpersonationSession.stale.pluck(:id).to_set
          render json: {
            impersonations: {
              open: ImpersonationSession.open.recent.includes(:superadmin, :target_user, :hub).map { |imp|
                session_json(imp).merge(stale: stale.include?(imp.id))
              },
              query: query,
              results: found.first(RESULTS_MAX).map { |m| candidate_json(m) },
              # Une ligne de plus que le plafond : c'est ce qui permet de DIRE que
              # la recherche déborde, au lieu de laisser croire au compte.
              truncated: found.size > RESULTS_MAX,
              results_max: RESULTS_MAX,
              # Les membres NON ACTIFS : ils n'ont que l'Espace Membre (aucune
              # adhésion d'équipe dans un hub). On n'entre pas dans un hub en leur
              # nom, on ouvre leur Espace Membre (`member_portal`).
              portal_results: portal_found.first(RESULTS_MAX).map { |m| portal_candidate_json(m) },
              portal_truncated: portal_found.size > RESULTS_MAX,
              journal: ImpersonationSession.closed.recent.includes(:superadmin, :target_user, :hub).limit(JOURNAL_MAX).map { |imp|
                session_json(imp).merge(
                  ended_at: imp.ended_at.iso8601,
                  target_role: imp.target_role,
                  target_role_label: imp.target_role.present? ? I18n.t("network.impersonation.role_#{imp.target_role}") : nil
                )
              }
            }
          }
        end

        def create
          target = User.find(params.require(:user_id))
          hub = Hub.find(params.require(:hub_id))
          if (refusal = ImpersonationSession.refusal(superadmin: Current.user, target: target, hub: hub))
            return render_error(refusal.to_s, :unprocessable_content, message: I18n.t("network.impersonation.#{refusal}"))
          end

          imp = start_impersonation!(target, hub)
          message = I18n.t("network.impersonation.started", name: imp.target_user.display_name)
          # La page rechargée le dit, comme en v1 (flash ; repris par l'app s'il le faut).
          request.flash[:notice] = message
          render json: { redirect: "/app", message: message }, status: :created
        rescue ImpersonationGestures::StackedImpersonation
          render_error("already_impersonating", :conflict, message: I18n.t("network.impersonation.already_impersonating"))
        end

        # Un membre non actif (aucune adhésion d'équipe) n'a que l'Espace Membre :
        # on lui ouvre CE portail, par le même jeton d'impersonation de 5 minutes
        # que la fiche contact (`ContactsManageable#impersonate`). Le portail
        # sait qu'il s'agit d'une prise d'identité : pas de visite marquée, les
        # gestes du membre restent refusés, le bandeau est là. La trace est
        # l'`Event` `my_semisto.impersonated` posé sur chaque fiche contact
        # reliée, comme depuis la fiche contact.
        def member_portal
          member = Member.find(params.require(:member_id))
          if Current.user.member_id == member.id
            return render_error("not_self", :unprocessable_content, message: I18n.t("network.impersonation.not_self"))
          end
          unless portal_only?(member)
            return render_error("has_team_access", :unprocessable_content, message: I18n.t("network.impersonation.has_team_access"))
          end

          member.contacts.each do |contact|
            recording = contact.recording || contact.send(:ensure_recording) || contact.reload.recording
            recording&.record_event!(actor: Current.user, action: "my_semisto.impersonated",
                                     details: { member_id: member.id, contact_id: contact.id, via: "network" })
          end
          url = MySemisto::Routing.verify_url(token: MySemisto::Token.generate_impersonation_token(member))
          # Sans adresse dédiée du portail, le portail est servi ICI (`/my`) : un
          # chemin, pour ne pas dépendre de l'hôte des e-mails (`default_url_options`).
          url = URI(url).request_uri unless MySemisto::Routing.dedicated_host
          render json: { redirect: url }, status: :created
        end

        private

        # Les membres sans AUCUNE adhésion d'équipe : ni compte, ni compte sans
        # hub. Ceux-là n'apparaissent jamais dans `search` (une ligne par
        # adhésion), c'est précisément pour eux que cette liste existe.
        def team_member_ids = User.joins(:memberships).where.not(member_id: nil).select(:member_id)

        def portal_only?(member) = !team_member_ids.where(member_id: member.id).exists?

        def search_portal_members(pattern)
          like = "%#{Member.sanitize_sql_like(pattern)}%"
          Member.where("members.name ILIKE :l OR members.email ILIKE :l", l: like)
            .where.not(id: team_member_ids)
            .where.not(id: Current.user.member_id)
            .order(Arel.sql("LOWER(COALESCE(NULLIF(members.name, ''), members.email))"))
            .limit(RESULTS_MAX + 1)
            .preload(member_enrollments: :hub)
            .to_a
        end

        def portal_candidate_json(member)
          hubs = member.member_enrollments.map(&:hub).compact.uniq
          {
            member_id: member.id,
            name: member.display_name,
            email: member.name.present? ? member.email : nil,
            hubs: hubs.map { |h| { id: h.id, name: h.name } },
            role_label: I18n.t("network.impersonation.role_portal")
          }
        end

        # Une ligne par (personne, hub) : l'écran qu'on veut voir est celui d'UN
        # hub précis. Même recherche que la v1 (`User.name_or_email_like`, #1063).
        def search(pattern)
          Membership.joins(:user, :hub)
            .where(users: { kind: "human" })
            .where.not(user_id: Current.user.id)
            .merge(User.name_or_email_like("%#{pattern}%"))
            .order("users.first_name", "users.last_name", "hubs.name")
            .limit(RESULTS_MAX + 1)
            .preload(:user, :hub)
            .to_a
        end

        # Le NOM COMPLET (on vient de chercher « delv », c'est « Camille Delvaux »
        # qu'on doit lire) ; l'e-mail ne se répète pas quand il EST le repli du nom.
        def candidate_json(membership)
          user = membership.user
          {
            user_id: user.id,
            name: user.full_name,
            display_name: user.display_name,
            email: user.composed_name.present? ? user.email_address : nil,
            hub: { id: membership.hub_id, name: membership.hub.name },
            role: membership.role,
            role_label: I18n.t("network.impersonation.role_#{membership.role}")
          }
        end

        def session_json(imp)
          {
            id: imp.id,
            superadmin: { id: imp.superadmin_id, name: imp.superadmin.display_name },
            target: { id: imp.target_user_id, name: imp.target_user.display_name },
            hub: { id: imp.hub_id, name: imp.hub.name },
            started_at: imp.started_at.iso8601
          }
        end
      end
    end
  end
end
