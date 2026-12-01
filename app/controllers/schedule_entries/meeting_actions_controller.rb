module ScheduleEntries
  # T5 Réunions (ISC-813/814, #997) — le relevé d'actions, sans jamais quitter
  # la page (D14) : ajout inline, édition dans le cadre de la ligne, « réglé en
  # séance » par un POST/DELETE nu (le HTML des lignes est DIFFUSÉ — un
  # button_to y embarquerait un jeton CSRF forgé hors session, donc le geste
  # part en fetch avec le jeton de LA page, patron `agenda-current` de T3), et
  # la PROMOTION en vrai to-do par une modale chargée paresseusement (frame par
  # utilisateur : elle liste les projets DU promoteur, jamais diffusée).
  #
  # Aucune garde organisateurs (D2) : quiconque voit l'événement écrit ici — la
  # frontière d'accès est `visible_recording!`, la même que la page. La borne
  # de la promotion (projets accessibles au promoteur) vit AU MODÈLE
  # (`MeetingAction#promote!`) ; ce contrôleur la TRADUIT en 403, jamais ne la
  # réécrit.
  class MeetingActionsController < ApplicationController
    before_action :require_hub
    before_action :set_entry

    rescue_from MeetingAction::ProjectOffLimits, with: :projet_hors_acces
    rescue_from MeetingAction::AlreadyPromoted, with: :deja_promue
    rescue_from MeetingAction::NoTodolist, with: :sans_liste
    # La modale de détail sans tâche née (description, sous-tâches) : 422 nu,
    # comme avant que l'écriture ne descende au modèle.
    rescue_from MeetingAction::NoTodo, with: :sans_tache

    def create
      # 2026-11-11 — le projet choisi (facultatif) : la tâche y naît sans liste.
      cible = params.dig(:meeting_action, :target_project_id).presence
      action = @entry.meeting_actions.new(action_params.merge(created_by: Current.user, target_project_id: cible))
      action.position = (@entry.meeting_actions.maximum(:position) || -1) + 1
      if action.save
        rejouer_liste(formulaire: MeetingAction.new)
      else
        rejouer_formulaire(action, status: :unprocessable_content)
      end
    end

    # La ligne seule, dans son cadre — la porte de sortie du mode édition.
    def show
      @action = @entry.meeting_actions.find(params[:id])
    end

    def edit
      @action = @entry.meeting_actions.find(params[:id])
    end

    def update
      action = @entry.meeting_actions.find(params[:id])
      # 2026-10-13 — les assignés (un ou plusieurs) passent par `assign!`, la
      # porte qui tient la tâche née ET le porteur. Le champ caché vide du
      # formulaire rend la clé PRÉSENTE même quand on retire tout le monde.
      # Une seule transaction : le texte et les assignés font UNE diffusion.
      enregistree = MeetingAction.transaction do
        action.update(action_params.except(:assignee_ids)).tap do |ok|
          action.assign!(action_params[:assignee_ids]) if ok && action_params.key?(:assignee_ids)
        end
      end
      if enregistree
        rejouer_liste
      else
        @action = action
        render :edit, status: :unprocessable_content
      end
    end

    def destroy
      @entry.meeting_actions.find(params[:id]).destroy!
      rejouer_liste
    end

    # « Réglé en séance » — POST coche, DELETE décoche : l'état voulu voyage
    # dans la méthode, jamais un toggle aveugle (deux onglets, deux clics). La
    # réponse est un 204 : le nouvel état revient par la diffusion, chez tout
    # le monde, l'acteur compris.
    def done_inline
      @entry.meeting_actions.find(params[:id]).settle!
      head :no_content
    end

    def undo_inline
      @entry.meeting_actions.find(params[:id]).unsettle!
      head :no_content
    end

    # La MODALE de promotion (mockup Modales) — chargée dans la frame par
    # utilisateur : le select ne liste que les couples « Projet · Liste » que
    # CE promoteur peut ouvrir. L'écran propose, le modèle dispose.
    def promotion
      @action = @entry.meeting_actions.find(params[:id])
      # ISC-1453 — groupées par projet : le <select> à <optgroup> que
      # `select-search` lit. ISC-1454 — et les projets où une liste peut naître.
      @groups = MeetingAction.promotion_groups(Current.user, Current.hub)
      @projets_pour_liste = MeetingAction.promotion_projects(Current.user, Current.hub)
    end

    # Le geste, TROIS cas et une seule porte (ISC-1055, ISC-1454) :
    #   • un nom de liste neuve est donné → la liste naît dans le projet choisi
    #     ET la tâche y part, en une transaction au modèle — ce cas PRIME sur le
    #     select, qui garde toujours une valeur (il n'a pas d'invite) ;
    #   • la tâche existe déjà (elle est née avec l'action, ISC-1053) → on la
    #     DÉPLACE vers la liste choisie, avec sa descendance ;
    #   • elle n'existe pas (projet de la réunion sans outil To-dos) → on la
    #     compose, exactement comme le faisait « En faire un to-do ».
    # Succès = la frame de la modale est vidée (le <dialog> quitte le DOM, donc
    # l'écran) ; la ligne revient par la diffusion.
    def promote
      action = @entry.meeting_actions.find(params[:id])
      liste_neuve = liste_neuve_params
      if liste_neuve[:name].present?
        action.promote_into_new_list!(by: Current.user,
                                      project_id: liste_neuve[:project_id],
                                      name: liste_neuve[:name],
                                      assignee_id: params[:assignee_id],
                                      due_on: params[:due_on])
      elsif action.promoted?
        action.reparent_todo!(by: Current.user, todolist_recording_id: params[:todolist_recording_id])
      else
        action.promote!(by: Current.user,
                        todolist_recording_id: params[:todolist_recording_id],
                        assignee_id: params[:assignee_id],
                        due_on: params[:due_on])
      end
      render turbo_stream: turbo_stream.update(
        ActionView::RecordIdentifier.dom_id(@entry, :meeting_actions_promote), ""
      )
    end

    # ISC-1056 — LA MODALE DE DÉTAIL : le libellé, sa tâche, la description et
    # les sous-tâches, sans quitter la réunion. Chargée paresseusement dans la
    # frame par utilisateur (patron de la modale de rangement) — jamais
    # diffusée : elle porte des jetons CSRF et des liens de projet.
    def detail
      @action = @entry.meeting_actions.find(params[:id])
    end

    # ISC-1057 — LA MODALE DE CONFIRMATION. Elle NOMME ce qui part : le libellé
    # de l'action, et la tâche créée avec son « Projet · Liste » quand il y en
    # a une. Une confirmation qui ne dit pas ce qu'elle détruit n'en est pas une.
    def deletion
      @action = @entry.meeting_actions.find(params[:id])
    end

    # ISC-1056 — la DESCRIPTION, écrite dans les notes du to-do né (le champ que
    # la fiche tâche affiche déjà : `Todo#notes`, aucun champ nouveau). Le
    # paragraphe d'origine — le lien retour vers la réunion — est PRÉSERVÉ en
    # tête : c'est lui qui permet de retrouver le contexte trois mois plus tard.
    # Enregistrement à la volée (`blur`), patron de MeetingNote : pas de bouton.
    #
    # L'écriture vit au MODÈLE (`write_todo_description!`) depuis la parité
    # interface ↔ API : l'API emprunte la même porte. Sans tâche, `NoTodo` → 422.
    def description
      @action = @entry.meeting_actions.find(params[:id])
      @action.write_todo_description!(params[:description].to_s)
      head :no_content
    end

    # ISC-1056 — une SOUS-TÂCHE de la tâche née. Composition d'un `Todo` enfant
    # par le chemin de la spine, comme `SubtasksController` : rien de parallèle.
    # La composition vit au MODÈLE (`add_todo_subtask!`) — l'API y passe aussi.
    def subtasks
      @action = @entry.meeting_actions.find(params[:id])
      @action.add_todo_subtask!(params[:title], by: Current.user)
      render :detail
    end

    # La coche d'une sous-tâche — `Todo#complete!` / `reopen!`, les portes du
    # modèle (guetteurs #600 compris). Bornée aux ENFANTS de CETTE tâche : un id
    # forgé pointant ailleurs ne correspond à rien.
    def toggle_subtask
      @action = @entry.meeting_actions.find(params[:id])
      @action.toggle_todo_subtask!(params[:subtask_id], by: Current.user)
      render :detail
    end

    private

    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
    end

    def action_params
      params.require(:meeting_action).permit(:body, :owner_id, assignee_ids: [])
    end

    # ISC-1454 — les deux champs de la liste neuve, tels que la modale les
    # envoie. Un `new_todolist` absent, ou forgé en chaîne, vaut « pas de liste
    # neuve » : le geste retombe sur le select, jamais sur une erreur 500.
    def liste_neuve_params
      brut = params[:new_todolist]
      return {} unless brut.is_a?(ActionController::Parameters)

      p = brut.permit(:project_id, :name)
      { project_id: p[:project_id], name: p[:name].to_s.squish }
    end

    def projet_hors_acces = head(:forbidden)
    def deja_promue = head(:conflict)
    def sans_liste = head(:unprocessable_content)
    def sans_tache = head(:unprocessable_content)

    # La réponse de l'acteur : la liste rejouée, et le formulaire d'ajout remis
    # à neuf après une création réussie. Les AUTRES viewers reçoivent la même
    # liste par la diffusion du modèle. `update` et pas `replace` : le partial
    # ne ré-émet pas le div porteur de l'id (leçon T2, mesurée au navigateur).
    def rejouer_liste(formulaire: nil)
      streams = [ turbo_stream.update(
        ActionView::RecordIdentifier.dom_id(@entry, :meeting_actions_stream),
        partial: "schedule_entries/meeting_actions/stream", locals: { entry: @entry }
      ) ]
      if formulaire
        streams << turbo_stream.replace(
          ActionView::RecordIdentifier.dom_id(@entry, :meeting_actions_form),
          partial: "schedule_entries/meeting_actions/form",
          locals: { entry: @entry, recording: @recording, action_item: formulaire }
        )
      end
      render turbo_stream: streams
    end

    # Une création invalide (texte vide…) rejoue le FORMULAIRE avec ses
    # erreurs, la liste ne bouge pas.
    def rejouer_formulaire(action, status:)
      render turbo_stream: turbo_stream.replace(
        ActionView::RecordIdentifier.dom_id(@entry, :meeting_actions_form),
        partial: "schedule_entries/meeting_actions/form",
        locals: { entry: @entry, recording: @recording, action_item: action }
      ), status: status
    end
  end
end
