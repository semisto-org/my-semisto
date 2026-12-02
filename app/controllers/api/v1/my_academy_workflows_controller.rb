module Api
  module V1
    # v2 : l'onglet « Workflow » d'une session Academy (`:id` = recording de la
    # ParticipantList), pour l'écran React `/app/academy/sessions/:id/workflow`,
    # jumeau de `ParticipantLists::WorkflowsController#show`.
    #
    # LA GARDE EST CELLE DE L'ÉCRAN v1 (`visible_recording!`) : scope `projecto`,
    # la liste OUVRABLE par la personne, une activité `kind: academy`, outil
    # éteint dans le hub = 404. Aucun grant `academio` (ISC-838). Comme la v1,
    # la lecture synchronise les échéances avec les séances
    # (`WorkflowPlanner.sync!`). Les gestes passent par
    # `/api/v1/participant_lists/:id/workflow/…`.
    class MyAcademyWorkflowsController < TrainingToolController
      def show
        list = openable_recordings.where(recordable_type: "ParticipantList").find(params[:id])
        raise ActiveRecord::RecordNotFound unless list.bucket&.academy?
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(list.tool_kind)

        activity = list.bucket
        runs = activity.workflow_started_at ? ::Academio::WorkflowPlanner.sync!(activity).includes(:step, :action, :todo_recording).to_a : []
        render json: AcademySessionWorkflowResource.new(
          { list: list, activity: activity, runs: runs, lecture: !activity.writable_by?(Current.user),
            page_session: ::Academio::PageSession.new(list) }
        ).serialize
      end
    end
  end
end
