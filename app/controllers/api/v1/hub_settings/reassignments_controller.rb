module Api
  module V1
    module HubSettings
      # « Réassigner le travail de quelqu'un » par l'API, en deux temps comme à
      # l'écran : on VOIT combien (`GET …/preview`), puis on valide (`POST`).
      # Le geste est `MassReassignment` — sa validation et son application, sans
      # une ligne recopiée ici.
      #
      #   person_id  — de QUI (membre du hub)
      #   project_id — dans UN projet actif du hub (facultatif : sinon tout le hub)
      #   mass_action — reassign | unassign | add
      #   target_id  — À QUI (reassign, add)
      class ReassignmentsController < BaseController
        def preview
          person = people.find(params.require(:person_id))
          render json: { counts: reassignment(person, action: "unassign").counts }
        end

        def create
          person = people.find_by(id: params.require(:person_id))
          geste = reassignment(person, action: params.require(:mass_action),
                                       target: people.find_by(id: params[:target_id]))
          return render_error("invalid_reassignment", :unprocessable_content) unless geste.valid?

          touches = geste.apply!
          render json: { touched: touches, total: touches.values.sum }
        end

        private

        def people = current_hub.users

        def project
          return nil if params[:project_id].blank?

          current_hub.projects.active.where(is_template: false).find(params[:project_id])
        end

        def reassignment(person, action:, target: nil)
          MassReassignment.new(hub: current_hub, person: person, project: project,
                               action: action, target: target, actor: Current.user)
        end
      end
    end
  end
end
