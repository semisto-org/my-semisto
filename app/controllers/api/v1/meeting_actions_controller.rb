module Api
  module V1
    # T5 Réunions (ISC-813/814/822) — le relevé d'actions d'un événement par
    # l'API : CRUD + « réglé en séance » + PROMOTION en vrai to-do, via le
    # recording de l'événement (patron AgendaItem/CampfireLines — l'annexe
    # s'expose par son parent, jamais en ressource parallèle).
    #
    # Deux régimes d'accès, et c'est le cœur de la tranche :
    #   • les actions elles-mêmes sont OUVERTES (D2) — quiconque VOIT
    #     l'événement crée, édite, attribue, règle, supprime ;
    #   • la PROMOTION est bornée AU MODÈLE aux projets accessibles au porteur
    #     du jeton (`MeetingAction#promote!`) — ce contrôleur la TRADUIT : un
    #     projet hors accès repart en 403 `project_off_limits`, quelle que soit
    #     la porte empruntée.
    class MeetingActionsController < BaseController
      before_action { require_scope!(:projecto) }

      rescue_from MeetingAction::ProjectOffLimits, with: :project_off_limits
      rescue_from MeetingAction::AlreadyPromoted, with: :already_promoted
      rescue_from MeetingAction::NoTodolist, with: :no_todolist
      rescue_from MeetingAction::NoTodo, with: :no_todo

      def index
        render json: { meeting_actions: entry.meeting_actions.includes(:owner, :created_by).map { |a| serialize(a) } }
      end

      # `todolist_recording_id` (une liste de « Tâches ») ou `project_id` (un projet,
      # une activité Academy) : où la tâche naît ; sans l'un ni l'autre, là où la
      # réunion range les siennes (`ScheduleEntry#default_task_list!`).
      #
      # ISC-1053 (#1167) — la réponse porte la tâche NÉE avec l'action et le
      # titre de sa liste : un client qui crée une action sait immédiatement où
      # atterrit le travail, sans second appel.
      def create
        action = entry.meeting_actions.new(action_params.merge(created_by: Current.user,
                                                               target_project_id: params[:project_id].presence,
                                                               target_list_id: params[:todolist_recording_id].presence))
        # Ajout EN QUEUE par défaut — le défaut de colonne (0) n'est pas une
        # position, c'est un placeholder : sans ceci, tout arriverait « premier ».
        action.position = (entry.meeting_actions.maximum(:position) || -1) + 1 if params[:position].blank?
        action.save!
        action.assign!(params[:assignee_ids]) if params.key?(:assignee_ids)
        render json: { meeting_action: serialize(action.reload),
                       todo_recording_id: action.todo_recording_id,
                       todolist_title: action.todo_recording&.parent&.title }, status: :created
      end

      def update
        action = entry.meeting_actions.find(params[:id])
        action.update!(action_params)
        # 2026-10-13 — plusieurs assignés : la même porte que l'écran.
        action.assign!(params[:assignee_ids]) if params.key?(:assignee_ids)
        render json: { meeting_action: serialize(action.reload) }
      end

      def destroy
        entry.meeting_actions.find(params[:id]).destroy!
        head :no_content
      end

      # POST coche, DELETE décoche — l'état voulu voyage dans la méthode.
      def done_inline
        action = entry.meeting_actions.find(params[:id])
        action.settle!
        render json: { meeting_action: serialize(action) }
      end

      def undo_inline
        action = entry.meeting_actions.find(params[:id])
        action.unsettle!
        render json: { meeting_action: serialize(action) }
      end

      # ISC-814 — la promotion : project_id (obligatoire à défaut de liste),
      # todolist_recording_id (sinon la première liste du projet), assignee_id
      # (humain du hub, re-filtré au modèle), due_on (JAMAIS de défaut).
      def promote
        action = entry.meeting_actions.find(params[:id])
        recording = action.promote!(by: Current.user,
                                    project_id: params[:project_id],
                                    todolist_recording_id: params[:todolist_recording_id],
                                    assignee_id: params[:assignee_id],
                                    due_on: params[:due_on])
        render json: { meeting_action: serialize(action), todo_recording_id: recording.id }, status: :created
      end

      # ISC-1055/1059 — RANGER la tâche : `project_id` OU `todolist_recording_id`.
      # La garde (« ce projet t'est-il ouvert ? ») vit AU MODÈLE ; ce contrôleur
      # la traduit — 422 `project_off_limits`, 422 `no_todolist`, 422 `no_todo`
      # quand l'action n'a pas (encore) de tâche.
      def todo
        action = entry.meeting_actions.find(params[:id])
        recording = action.reparent_todo!(by: Current.user,
                                          project_id: params[:project_id],
                                          todolist_recording_id: params[:todolist_recording_id])
        render json: { meeting_action: serialize(action.reload), todo_recording_id: recording.id }
      end

      # ── Parité interface ↔ API — la MODALE DE DÉTAIL (ISC-1056) et la liste
      # neuve (ISC-1454). Les quatre gestes empruntent la méthode de modèle que
      # l'écran appelle ; sans tâche née, 422 `no_todo`.

      # PATCH …/description — `description` (HTML) écrite dans les notes de la
      # tâche, sous le paragraphe d'origine (lien retour vers la réunion).
      def description
        action = entry.meeting_actions.find(params[:id])
        action.write_todo_description!(params[:description].to_s)
        render json: { meeting_action: serialize(action), description_html: action.todo_description_html }
      end

      # POST …/subtasks — `title` : une sous-tâche de la tâche née. Un titre
      # vide ne compose rien (422 `title_missing`, là où l'écran ne fait rien).
      def subtasks
        action = entry.meeting_actions.find(params[:id])
        under = action.add_todo_subtask!(params[:title], by: Current.user)
        return render_error("title_missing", :unprocessable_content) if under.nil?

        render json: { meeting_action: serialize(action), subtask: serialize_subtask(under) }, status: :created
      end

      # PATCH …/subtasks/{subtask_id} — coche ou décoche (bascule, comme
      # l'écran). Une sous-tâche qui n'est pas un enfant de CETTE tâche : 404.
      def toggle_subtask
        action = entry.meeting_actions.find(params[:id])
        under = action.toggle_todo_subtask!(params[:subtask_id], by: Current.user)
        render json: { meeting_action: serialize(action), subtask: serialize_subtask(under.recording) }
      end

      # POST …/new_todolist — `project_id`, `name` (+ `assignee_id`, `due_on`
      # si la tâche n'est pas encore née) : la liste NAÎT dans le projet et la
      # tâche y part, en une transaction (`MeetingAction#promote_into_new_list!`).
      # 403 `project_off_limits` (projet où l'on n'écrit pas), 422 `no_todolist`
      # (projet sans outil To-dos), 422 `name_missing`.
      def new_todolist
        action = entry.meeting_actions.find(params[:id])
        return render_error("name_missing", :unprocessable_content) if params[:name].to_s.squish.blank?

        action.promote_into_new_list!(by: Current.user, project_id: params.require(:project_id),
                                      name: params[:name], assignee_id: params[:assignee_id],
                                      due_on: params[:due_on])
        action.reload
        render json: { meeting_action: serialize(action), todo_recording_id: action.todo_recording_id,
                       todolist_recording_id: action.todo_recording&.parent_id }, status: :created
      end

      private

      def serialize_subtask(recording)
        { recording_id: recording.id, title: recording.title, completed: recording.recordable.completed? }
      end

      def entry
        @entry ||= visible_recordings.where(recordable_type: "ScheduleEntry")
                                     .find(params[:recording_id]).recordable
      end

      def action_params
        params.permit(:body, :owner_id, :position)
      end

      # ISC-1059 — sur `todo`, l'issue demande un 422 : le refus n'est pas
      # « tu n'as pas le droit d'écrire ici », c'est « cette cible-là ne convient
      # pas ». `promote` garde son 403 historique, contrat d'API déjà publié.
      def project_off_limits
        render_error("project_off_limits", action_name == "todo" ? :unprocessable_content : :forbidden)
      end
      def already_promoted = render_error("already_promoted", :conflict)
      def no_todolist = render_error("no_todolist", :unprocessable_content)
      def no_todo = render_error("no_todo", :unprocessable_content)

      def serialize(action)
        {
          id: action.id,
          body: action.body,
          owner_id: action.owner_id,
          assignee_ids: action.assignee_ids,
          created_by_id: action.created_by_id,
          done_inline_at: action.done_inline_at,
          todo_recording_id: action.todo_recording_id,
          # ISC-1059 — où vit la tâche, et si l'assigné peut seulement l'ouvrir.
          todo_project: action.todo_place,
          todo_todolist: action.todo_recording&.parent&.title,
          assignee_has_project_access: action.assignee_has_project_access?,
          position: action.position,
          created_at: action.created_at,
          updated_at: action.updated_at
        }
      end
    end
  end
end
