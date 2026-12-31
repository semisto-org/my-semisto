module Api
  module V1
    module Adminland
      # Parité interface ↔ API (2026-10-05) — « Merge people » (#549, Basecamp
      # Adminland) : fusionner deux comptes en double. `survivor_id` SURVIT,
      # `absorbed_id` est absorbé. DÉFINITIF.
      #
      # Mêmes gardes que l'écran (`Adminland::PeopleMergesController`) :
      #   • admin du hub courant (`require_admin` → `require_api_admin!`), derrière
      #     le scope `projecto` comme la gestion des adhésions (`/member_enrollments`) ;
      #   • les deux comptes sont des humains du hub courant (sinon 404) ;
      #   • un compte présent dans un AUTRE hub exige un superadmin — la règle
      #     vit au modèle, `User.merge_out_of_reach`, partagée avec l'écran ;
      #   • la mécanique est celle du modèle (`User#merge_into!` → UserMerge).
      #
      # `dry_run=true` rend le récapitulatif chiffré (`User#merge_preview`) sans
      # rien toucher — l'étape « l'écran dit COMBIEN » avant de valider.
      #
      # v2 : l'écran React « Fusionner des personnes » du hub (`/app/hub/settings/people-merges`,
      # v1 `/adminland/people_merges/new`) lit en plus la liste des humains DU HUB (`index`,
      # la liste déroulante de la v1, cherchable ici) et le récapitulatif nomme les deux comptes.
      # La fusion est REFUSÉE pendant une prise d'identité (403 `impersonation_refused`) : on ne
      # fusionne pas de comptes « en son nom ».
      class PeopleMergesController < Api::V1::BaseController
        RESULTS_MAX = 50

        before_action -> { require_scope!(:projecto) }
        before_action :require_api_admin!

        # GET /adminland/people_merges?q=&ids=1,2 : les humains du hub (jamais ceux d'un autre hub).
        # `ids` relit deux comptes précis (le préremplissage `survivor_id` / `absorbed_id` de la page v1) ;
        # `q` cherche dans le nom ou l'e-mail. `out_of_reach` : le compte est aussi dans un AUTRE hub, ce qui
        # exige un superadmin (sans nommer cet autre hub).
        def index
          query = params[:q].to_s.strip
          people = current_hub.users.where(kind: "human")
          ids = params[:ids].to_s.split(",").filter_map { |i| Integer(i, exception: false) }.first(2)
          found =
            if ids.any?
              people.where(id: ids)
            elsif query.present?
              people.merge(User.name_or_email_like("%#{User.sanitize_sql_like(query)}%"))
            else
              people.none
            end
          found = found.order(:first_name, :last_name, :id).limit(RESULTS_MAX + 1).to_a
          shown = found.first(RESULTS_MAX)
          outside = User.merge_out_of_reach(actor: Current.user, hub: current_hub, people: shown).map(&:id)
          render json: {
            people_merges: {
              query: query,
              results: shown.map { |u| person_json(u, out_of_reach: outside.include?(u.id)) },
              truncated: found.size > RESULTS_MAX,
              results_max: RESULTS_MAX
            }
          }
        end

        def create
          return refuse_impersonation if impersonating?

          people = current_hub.users.where(kind: "human")
          survivor = people.find(params.require(:survivor_id))
          absorbed = people.find(params.require(:absorbed_id))
          return render_error("same_person", :unprocessable_content, message: I18n.t("ui.merge_people_same")) if survivor == absorbed

          elsewhere = User.merge_out_of_reach(actor: Current.user, hub: current_hub, people: [ survivor, absorbed ])
          if elsewhere.any?
            return render_error("needs_superadmin", :forbidden, people: elsewhere.map(&:id),
                                message: I18n.t("ui.merge_people_needs_superadmin", people: elsewhere.map(&:display_name).join(", ")))
          end

          if ActiveModel::Type::Boolean.new.cast(params[:dry_run])
            return render json: {
              preview: survivor.merge_preview(absorbed),
              survivor: person_json(survivor),
              absorbed: person_json(absorbed).merge(alias_email: absorbed.email_address)
            }
          end

          absorbed_name = absorbed.display_name
          survivor.merge_into!(absorbed, actor: Current.user)
          render json: { survivor_id: survivor.id, absorbed_id: absorbed.id, merged: true,
                         message: I18n.t("ui.merge_people_done", absorbed: absorbed_name, survivor: survivor.display_name) }
        rescue User::MergeError => e
          render_error("merge_refused", :unprocessable_content, messages: [ e.message ])
        end

        private

        def refuse_impersonation
          render_error("impersonation_refused", :forbidden, message: I18n.t("network.people_merges.impersonation_refused"))
        end

        # Même forme que le réseau (`Network::PeopleMergesController#person_json`), mais `hubs` ne nomme que le hub
        # courant : un admin de hub ne lit pas les noms des autres hubs d'un compte.
        def person_json(user, out_of_reach: false)
          {
            id: user.id,
            name: user.full_name,
            display_name: user.display_name,
            email: user.composed_name.present? ? user.email_address : nil,
            hubs: [ { id: current_hub.id, name: current_hub.name } ],
            out_of_reach: out_of_reach
          }
        end
      end
    end
  end
end
