module Api
  module V1
    module Network
      # v2 : « Fusionner des personnes » (v1 `Adminland::PeopleMergesController`, #549),
      # pour l'écran React `/app/network/people-merges`. DÉFINITIF.
      #
      #   GET  /network/people_merges?q=  → recherche d'une personne (tous hubs)
      #   POST /network/people_merges     → récapitulatif (dry_run) ou fusion
      #
      # Ce geste est irréversible et traverse les hubs (un `User` est global) :
      #   • superadmin seulement, scope `network` (garde de `Network::BaseController`) ;
      #   • geste d'ÉCRAN, lecture comprise (`require_screen!`) : aucun jeton Bearer ne
      #     liste les membres de tous les hubs ni ne fusionne ;
      #   • REFUSÉ pendant une prise d'identité (403 `impersonation_refused`), avant
      #     même le contrôle de rôle : en prenant l'identité de quelqu'un on ne
      #     fusionne pas des comptes « en son nom » ;
      #   • la fusion exige `confirmed=true` : le client a montré le récapitulatif et
      #     nommé les deux personnes avant d'envoyer.
      # La mécanique n'est PAS réécrite : `User#merge_preview` et `User#merge_into!`
      # (→ UserMerge), exactement comme l'écran v1.
      class PeopleMergesController < BaseController
        before_action :require_screen!

        RESULTS_MAX = 50

        def index
          query = params[:q].to_s.strip
          found = query.present? ? search(query) : []
          render json: {
            people_merges: {
              query: query,
              results: found.first(RESULTS_MAX).map { |u| person_json(u) },
              truncated: found.size > RESULTS_MAX,
              results_max: RESULTS_MAX
            }
          }
        end

        def create
          people = User.where(kind: "human")
          survivor = people.find(params.require(:survivor_id))
          absorbed = people.find(params.require(:absorbed_id))
          return render_error("same_person", :unprocessable_content) if survivor == absorbed

          if ActiveModel::Type::Boolean.new.cast(params[:dry_run])
            return render json: {
              preview: survivor.merge_preview(absorbed),
              survivor: person_json(survivor),
              absorbed: person_json(absorbed).merge(alias_email: absorbed.email_address)
            }
          end

          unless ActiveModel::Type::Boolean.new.cast(params[:confirmed])
            return render_error("confirmation_required", :unprocessable_content)
          end

          absorbed_name = absorbed.display_name
          survivor.merge_into!(absorbed, actor: Current.user)
          render json: { survivor_id: survivor.id, absorbed_id: absorbed.id, merged: true,
                         message: I18n.t("ui.merge_people_done", absorbed: absorbed_name, survivor: survivor.display_name) }
        rescue User::MergeError => e
          render_error("merge_refused", :unprocessable_content, messages: [ e.message ])
        end

        private

        # Avant le contrôle de portée ET de rôle : la personne dont on a pris
        # l'identité n'a ni le scope `network` ni le rôle superadmin, mais le
        # refus doit dire la vraie raison.
        def require_scope!(scope)
          return if performed?
          return refuser_prise_identite if Current.impersonation
          super
        end

        def require_superadmin!
          return if performed?
          return refuser_prise_identite if Current.impersonation
          super
        end

        def refuser_prise_identite
          render_error("impersonation_refused", :forbidden, message: I18n.t("network.people_merges.impersonation_refused"))
        end

        def search(pattern)
          User.where(kind: "human")
              .merge(User.nom_ou_email_like("%#{pattern}%"))
              .order(:first_name, :last_name, :id)
              .limit(RESULTS_MAX + 1)
              .preload(memberships: :hub)
              .to_a
        end

        def person_json(user)
          {
            id: user.id,
            name: user.full_name,
            display_name: user.display_name,
            email: user.composed_name.present? ? user.email_address : nil,
            hubs: user.memberships.map { |m| { id: m.hub_id, name: m.hub.name } }.sort_by { |h| h[:name] }
          }
        end
      end
    end
  end
end
