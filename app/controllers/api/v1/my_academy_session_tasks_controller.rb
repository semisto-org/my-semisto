module Api
  module V1
    # v2 : l'onglet « Tâches » d'une session Academy (`/app/academy/sessions/:id/taches`),
    # jumeau de l'écran v1 `participant_lists/tasks` (`ParticipantLists::TasksController`).
    #
    # Les vraies to-dos de l'outil Tâches de la session, lues par `TachesDuProjet`,
    # la matière de l'onglet Tâches d'un projet v2 : cocher et ajouter dans une
    # liste passent par les portes existantes (PATCH /recordings/:id,
    # POST /todolists/:id/todos). Deux gestes propres à l'onglet, comme en v1 :
    #   · « Ajouter une tâche » (titre, échéance, pour qui) dans les tâches libres
    #     de la session (`TodoComposer.add!`, comme `TodosController#create`) ;
    #   · « Activer les tâches » : installer l'outil sur une session qui n'en a
    #     pas (`Academio::SessionTasks.todoset!`, comme `tasks#seed`).
    #
    # LA GARDE EST CELLE DE L'ÉCRAN v1 (`visible_recording!`) : scope `projecto`,
    # la liste OUVRABLE, une activité `academy`, outil Formation éteint = 404.
    # Aucun grant. Écrire demande d'écrire dans le projet : 403 `read_only_project`.
    class MyAcademySessionTasksController < TrainingToolController
      def show
        list = liste!
        render json: AcademySessionTachesResource.call(::Academio::PageSession.new(list), user: Current.user, lecture: lecture?)
      end

      def create
        list = liste!
        activity = list.bucket
        ensure_writable!(activity)
        return render_error("tool_unavailable", :unprocessable_content) unless Tool.hub_offers?("todoset", activity.hub)
        # Le champ v1 est `required` : une tâche sans titre ne se pose pas.
        return render_error("title_required", :unprocessable_content) if params[:title].to_s.squish.empty?
        # Une échéance illisible se dit, au lieu de poser la tâche sans elle.
        return render_error("invalid_due_on", :unprocessable_content, field: "due_on") unless echeance_lisible?(params[:due_on])

        # Ajouter n'installe pas l'outil : c'est le geste « Activer les tâches ».
        racine = ::Academio::SessionTasks.todoset(activity)
        return render_error("tool_missing", :unprocessable_content) unless racine

        tache = TodoComposer.add!(racine.loose_todolist!(creator: Current.user), creator: Current.user, attrs: attributs_de_la_tache(activity), borner: false)
        render json: { tache: { id: tache.id, title: tache.title }, **absence(tache.recordable) }, status: :created
      end

      def seed
        list = liste!
        activity = list.bucket
        ensure_writable!(activity)
        return render_error("tool_unavailable", :unprocessable_content) unless Tool.hub_offers?("todoset", activity.hub)

        racine = ::Academio::SessionTasks.todoset!(activity, creator: Current.user)
        render json: { todoset_id: racine.id }, status: :created
      end

      private

      def liste!
        @liste ||= begin
          list = openable_recordings.where(recordable_type: "ParticipantList").find(params[:id])
          raise ActiveRecord::RecordNotFound unless list.bucket&.academy?
          raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(list.tool_kind)

          list
        end
      end

      def lecture? = !liste!.bucket.writable_by?(Current.user)

      def echeance_lisible?(brut)
        return true if brut.blank?

        Date.iso8601(brut.to_s.strip)
        true
      rescue Date::Error, ArgumentError
        false
      end

      # #823, comme `TodosController#create` v1 (`avertir_si_absents`) : l'absence
      # informe sans interdire ; la réponse dit qui est absent, phrase comprise.
      def absence(todo)
        absents = TodoComposer.absent_assignees(todo)
        return {} if absents.empty?

        { absent_assignees: absents.map { |u| { id: u.id, name: u.display_name, back_on: u.away_return_on } },
          avertissement: I18n.t("flash.todos.assignee_away", names: absents.map(&:display_name).to_sentence, count: absents.size,
                                                             on: I18n.l(absents.first.away_return_on, format: :short)) }
      end

      # « Pour » : seulement les membres de la session, comme le select v1.
      def attributs_de_la_tache(activity)
        p = params.permit(:title, :due_on, assignee_ids: [])
        ids = Array(p[:assignee_ids]).map(&:to_i)
        p.to_h.merge(assignee_ids: AcademySessionTachesResource.personnes(activity).map(&:id) & ids)
      end
    end
  end
end
