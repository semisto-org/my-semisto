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
      class PeopleMergesController < Api::V1::BaseController
        before_action -> { require_scope!(:projecto) }
        before_action :require_api_admin!

        def create
          people = current_hub.users.where(kind: "human")
          survivor = people.find(params.require(:survivor_id))
          absorbed = people.find(params.require(:absorbed_id))
          return render_error("same_person", :unprocessable_content) if survivor == absorbed

          ailleurs = User.merge_out_of_reach(actor: Current.user, hub: current_hub, people: [ survivor, absorbed ])
          if ailleurs.any?
            return render_error("needs_superadmin", :forbidden, people: ailleurs.map(&:id))
          end

          if ActiveModel::Type::Boolean.new.cast(params[:dry_run])
            return render json: { preview: survivor.merge_preview(absorbed) }
          end

          survivor.merge_into!(absorbed, actor: Current.user)
          render json: { survivor_id: survivor.id, absorbed_id: absorbed.id, merged: true }
        rescue User::MergeError => e
          render_error("merge_refused", :unprocessable_content, messages: [ e.message ])
        end
      end
    end
  end
end
