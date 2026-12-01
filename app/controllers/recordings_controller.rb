class RecordingsController < ApplicationController
  # #1170 (ISC-1072) — LES GESTES DE LA SPINE RÉSOLVENT PLUS LARGE, ET REFUSENT
  # AU MODÈLE. Ce contrôleur porte archiver, corbeille, restaurer, déplacer,
  # mettre en avant, clore un fil : autant de gestes qu'un lecteur non membre peut
  # désormais VOIR (la page s'ouvre) sans avoir le droit de les faire. Résolus par
  # `visible_recordings`, ils répondaient 404 — « ça n'existe pas » — sur un
  # élément qu'on venait de lire à l'écran. Résolus par `openable_recordings`, ils
  # butent sur `ProjectWriteGuarded` et répondent un 403 franc.
  include RecordingRouting

  before_action :require_hub
  before_action :garde_du_playbook

  def trash
    recording = openable_recordings.find(params[:id])
    # #782 — la garde d'un COMMENTAIRE était écrite côté vue seulement : le ···
    # ne proposait le geste qu'à l'auteur, mais un PATCH direct passait pour
    # n'importe quel membre qui VOYAIT le fil. C'est la leçon déjà payée deux
    # fois sur ce projet (#731, #771) : une règle posée dans la vue est une
    # règle que l'API et un formulaire forgé contournent. Elle descend donc ici,
    # sur le prédicat que l'UI lit déjà — un seul droit, deux lecteurs.
    #
    # Une ligne d'heures porte le même prédicat (`Timesheet#trashable_by?`) :
    # ses propres heures (ou l'admin du hub), et jamais une ligne déjà remboursée.
    return head :forbidden if %w[Comment Timesheet].include?(recording.recordable_type) &&
                              !recording.recordable.trashable_by?(Current.user)

    recording.trash!
    # TF-b — depuis le CADRE d'une ligne (en-tête Turbo-Frame), la réponse est
    # le RETRAIT du cadre : la ligne disparaît en place, l'écran ne bouge pas —
    # leur remote. Rediriger laisserait le cadre introuvable dans la réponse
    # (la ligne n'y est plus) et Turbo garderait une ligne périmée. Sans cadre
    # (pages d'item, sans JS), la redirection reste entière.
    return render_line_removal if line_frame_request?(recording)
    # #782 — un COMMENTAIRE disparaît EN PLACE, comme chez eux : la ligne s'en
    # va et l'écran ne bouge pas. Il n'a pas de cadre de ligne à retirer (le
    # branchement ci-dessus ne connaît que `todo_line_*` / `todolist_*`), donc
    # le retrait vise son ancre. Sans Turbo, la redirection revient sur la page
    # de son PORTEUR — jamais sur celle du projet, qui faisait perdre le message
    # ou la tâche qu'on était en train de lire.
    return render_comment_removal(recording) if recording.recordable_type == "Comment" && turbo_stream_request?

    redirect_to trash_return_path(recording), notice: t("flash.recordings.trashed")
  end

  # 1133 — archiver un enregistrement (distinct de la corbeille).
  # T-l — EN BLOC (ISC-363, généralisée depuis les colonnes) : archiver une
  # liste emmène ses tâches, un message ses commentaires — sinon la recherche
  # et l'API montrent des enfants actifs d'un parent invisible. Le timbre
  # commun (`archived_at`) rend la restauration exacte (restore_with_children!).
  def archive
    recording = openable_recordings.find(params[:id])
    recording.archive_with_children!
    # TF-b — même retrait en place que la corbeille (voir #trash).
    return render_line_removal if line_frame_request?(recording)
    redirect_to retour_path(recording) || project_path(recording.bucket), notice: t("flash.recordings.archived")
  end

  # ISC-363 — restauration EN BLOC : ce qui est parti avec le parent revient avec
  # lui. Avant, `restore` ne touchait que le recording visé — une colonne archivée
  # revenait donc VIDE, ses cartes restant archivées sans surface pour les voir.
  def restore
    recording = openable_recordings.find(params[:id])
    recording.restore_with_children!
    redirect_back fallback_location: project_path(recording.bucket), notice: t("flash.recordings.restored")
  end

  # Déplace un recording (et son sous-arbre de commentaires) vers le MÊME OUTIL
  # d'un autre projet — un document vers le coffre, un événement vers le
  # calendrier, un message vers le message board. Auparavant, tout atterrissait
  # sous le message board du projet cible, et la redirection partait vers
  # `message_path` quel que soit le type : un document déplacé disparaissait de
  # Docs & Fichiers. Le geste n'étant offert que sur les messages, le défaut
  # dormait — il se serait réveillé au premier écran qui l'aurait proposé.
  def move
    recording = openable_recordings.find(params[:id])
    # T-g — une TÂCHE se déplace vers une LISTE (du même projet ou d'un autre),
    # pas vers une racine d'outil : la destination arrive en
    # `destination_parent_id`, résolue dans les recordings VISIBLES (jamais un
    # id brut inter-hubs). La source est retenue AVANT le déplacement — c'est
    # elle qu'on continue de lire.
    if params[:destination_parent_id].present?
      source_set = recording.ancestor_todoset
      list = openable_recordings.where(recordable_type: Recording::TODO_CONTAINER_TYPES)
                               .find(params[:destination_parent_id])
      recording.move_to_list!(list, actor: Current.user)
      retour = params[:retour] == "todoset" && source_set&.recordable_type == "Todoset" &&
               todoset_return_path(source_set, q: params[:q].presence, display: params[:display].presence,
                                        completed: params[:completed].presence)
      redirect_to retour || recording_destination(recording),
                  notice: t("flash.recordings.moved", target: list.title)
      return
    end
    return head(:unprocessable_entity) unless recording.movable?
    target = current_hub.projects.find(params[:target_project_id])

    # #647 — une LISTE passe par ICI : elle EST enfant de racine d'outil, donc
    # `movable?`, donc la spine sait déjà la déménager. La SOURCE est retenue
    # AVANT le déplacement — après, `parent` est le todoset d'ARRIVÉE, et
    # « retour » ramènerait sur l'écran To-dos du mauvais projet.
    source_set = recording.parent
    recording.move_to_project!(target, actor: Current.user)
    retour = params[:retour] == "todoset" && source_set&.recordable_type == "Todoset" &&
             todoset_return_path(source_set, q: params[:q].presence, display: params[:display].presence,
                                      completed: params[:completed].presence)
    redirect_to retour || recording_destination(recording),
                notice: t("flash.recordings.moved", target: target.name)
  end

  # Copie un recording dans le même outil d'un autre projet. Ne sait dupliquer que
  # ce dont la copie a un sens évident : un titre et un corps riche. Pour le reste
  # (un téléversement, une carte, un événement daté), « copier » demanderait des
  # décisions qu'on ne peut pas prendre à la place de l'auteur — on refuse
  # franchement plutôt que de produire un objet du mauvais type, ce que faisait
  # l'ancienne version : elle fabriquait un `Message` quelle que soit la source.
  # Déplacé sur `Recording` (ISC-440) — alias conservé : le partial partagé
  # `shared/_recording_management` le nomme encore.
  COPYABLE_TYPES = Recording::COPYABLE_TYPES

  def copy
    recording = openable_recordings.find(params[:id])
    # T-h — une TÂCHE se copie vers une LISTE (la courante comprise — mesuré :
    # c'est Move qui l'exclut), commentaires en option. #648 — une LISTE se
    # copie vers un TODOSET, mêmes règles. Le type d'une destination se lit dans
    # la table du modèle, jamais dans l'id fourni par le client, et la
    # résolution reste VISIBLE (jamais un id brut inter-hubs).
    if params[:destination_parent_id].present?
      # #648/#649 — la table des destinations par SOURCE : une TÂCHE se copie
      # vers un CONTENEUR (liste ou groupe), une liste vers un todoset.
      types = recording.recordable_type == "Todo" ? Recording::TODO_CONTAINER_TYPES : [ Recording::COPY_DESTINATION_TYPE[recording.recordable_type] ].compact
      return head(:unprocessable_entity) if types.empty?
      destination = openable_recordings.where(recordable_type: types).find(params[:destination_parent_id])
      recording.copy_into!(destination, actor: Current.user, include_comments: params[:include_comments].present?)
      # L'ORIGINAL ne bouge pas (c'est une copie) : `retour_path` lit donc les
      # bons parents après coup — inutile de retenir la source, contrairement
      # au déplacement.
      redirect_to retour_path(recording) || recording_destination(recording),
                  notice: t("flash.recordings.copied", target: destination.title)
      return
    end
    return head(:unprocessable_entity) unless recording.copyable?
    target = current_hub.projects.find(params[:target_project_id])

    copy_recording = recording.copy_to_project!(target, actor: Current.user)
    redirect_to recording_destination(copy_recording), notice: t("flash.recordings.copied", target: target.name)
  end

  # ── #1062 (ISC-960/962) — MIS EN AVANT ─────────────────────────────────────
  #
  # Motif exact d'`archive` : `openable_recordings.find`, garde, retour. La garde
  # est le prédicat du MODÈLE (`spotlightable_by?`) — le même que lit le ··· et
  # le même que lit l'API. Une règle posée dans la vue est une règle que l'autre
  # porte contourne : ce projet l'a payé deux fois (#731, #771).
  def spotlight
    recording = openable_recordings.find(params[:id])
    return head :forbidden unless recording.spotlightable_by?(Current.user)

    recording.spotlight!(by: Current.user)
    respond_to_spotlight(recording, notice: t("flash.recordings.spotlighted"), flight: true)
  rescue ActiveRecord::RecordInvalid
    # Le plafond est validé AU MODÈLE : il tombe ici pour l'écran et là-bas pour
    # l'API, avec le même refus.
    respond_to_spotlight(recording, alert: t("flash.recordings.spotlight_cap", cap: Recording::SPOTLIGHT_CAP))
  end

  def unspotlight
    recording = openable_recordings.find(params[:id])
    # Retirer ne demande PAS que l'élément soit encore « hissable » (un type
    # sorti de la table des liens profonds, par exemple) : sinon une mise en
    # avant devenue non conforme resterait là pour toujours. Seule
    # l'appartenance au projet compte.
    return head :forbidden unless recording.spotlight_manageable_by?(Current.user)

    recording.unspotlight!(by: Current.user)
    respond_to_spotlight(recording, notice: t("flash.recordings.unspotlighted"))
  end

  # ISC-160 (it. 6) — clore/rouvrir les commentaires d'un recording. Le geste
  # vit ici (spine) : toute page d'item l'offre par le ··· partagé.
  def close_comments
    recording = openable_recordings.find(params[:id])
    recording.close_comments!(by: Current.user)
    redirect_back fallback_location: recording_destination(recording), notice: t("flash.recordings.comments_closed")
  end

  def reopen_comments
    recording = openable_recordings.find(params[:id])
    recording.reopen_comments!(by: Current.user)
    redirect_back fallback_location: recording_destination(recording), notice: t("flash.recordings.comments_reopened")
  end

  private

  # TF-b/TF-c — la requête vient-elle du cadre d'une LIGNE de tâche ou d'un
  # BLOC de liste ? L'en-tête `Turbo-Frame` porte l'id du cadre émetteur ; on
  # ne stream QUE pour eux — un id forgé ne pilote que l'écran du forgeur.
  #
  # Le cadre doit être CELUI du recording visé. Un groupe vit DANS le cadre de
  # sa liste (`todolist_<id>`) sans en avoir un à lui : l'archiver retirait le
  # bloc de liste entier, et la liste semblait archivée avec lui. Hors de son
  # propre cadre, le geste suit la redirection — Turbo en extrait le bloc de
  # liste re-rendu, le groupe en moins, en place.
  def line_frame_request?(recording)
    turbo_frame_request_id.to_s.match?(/\A(todo_line|todolist)_#{recording.id}\z/)
  end

  def render_line_removal
    render turbo_stream: turbo_stream.remove(turbo_frame_request_id)
  end

  def turbo_stream_request? = request.format.turbo_stream?

  # #1062 (ISC-962) — la réponse du geste. En Turbo : le libellé du ··· bascule,
  # la section du projet se réécrit, et un calque d'animation part vers le fil
  # d'Ariane — la page ne NAVIGUE pas. Sans JavaScript, un `redirect_back` avec
  # flash reste correct : le geste est complet des deux côtés.
  #
  # Les deux `replace` visent des ids qui peuvent être ABSENTS de l'écran courant
  # (on ne met pas en avant depuis la page du projet) : Turbo ignore une cible
  # introuvable, c'est exactement le comportement voulu — un seul rendu couvre
  # les deux écrans.
  def respond_to_spotlight(recording, notice: nil, alert: nil, flight: false)
    respond_to do |format|
      format.turbo_stream do
        flash.now[:notice] = notice if notice
        flash.now[:alert] = alert if alert
        render turbo_stream: spotlight_streams(recording, flight: flight && alert.nil?)
      end
      format.html do
        redirect_back fallback_location: recording_destination(recording), notice: notice, alert: alert
      end
    end
  end

  def spotlight_streams(recording, flight:)
    streams = [
      turbo_stream.replace(helpers.dom_id(recording, :spotlight_toggle),
                           partial: "shared/spotlight_toggle", locals: { recording: recording }),
      turbo_stream.replace("project_spotlights",
                           partial: "projects/spotlights", locals: { project: recording.bucket })
    ]
    streams << turbo_stream.append("tn-spotlight-flight", partial: "shared/spotlight_flight") if flight
    streams
  end

  def render_comment_removal(comment)
    render turbo_stream: turbo_stream.remove("comment_#{comment.id}")
  end

  # Où l'on revient d'un geste de corbeille SANS Turbo. Le retour « todoset »
  # d'une ligne de liste garde la priorité (il porte l'état de vue) ; un
  # commentaire revient à son porteur ; le reste retombe sur le projet.
  def trash_return_path(recording)
    return retour_path(recording) if retour_path(recording)
    return comment_parent_path(recording) || project_path(recording.bucket) if recording.recordable_type == "Comment"
    return timesheet_return_path if recording.recordable_type == "Timesheet"
    return playbook_trash_return_path(recording) if recording.recordable_type.start_with?("Playbook")
    # 2026-10-27 — un post-it retiré revient à sa rétro, une rétro à la liste.
    return retrospective_path(recording.parent, step: recording.recordable.step) if recording.recordable_type == "RetroNote"
    return retrospective_board_path(recording.parent) if recording.recordable_type == "Retrospective"

    project_path(recording.bucket)
  end

  # Une ligne d'heures n'a pas de page, et son projet n'est pas l'endroit d'où
  # l'on vient : on la supprime depuis « Mes heures » ou depuis la fiche d'un
  # événement (ISC-1460). On revient donc à l'un ou à l'autre — « Mes heures »
  # avec SA plage, sinon le ménage d'un trimestre retombe sur l'année à chaque
  # ligne. L'événement arrive en ID et passe par la même porte que l'écran
  # (`visible_recording!`), jamais en chemin : un chemin soumis serait une
  # redirection ouverte.
  def timesheet_return_path
    evenement = begin
      params[:evenement].presence && visible_recording!("ScheduleEntry", params[:evenement])
    rescue ActiveRecord::RecordNotFound
      nil
    end
    return schedule_entry_path(evenement) if evenement

    my_timesheets_path(params.permit(:from, :to, :preset).to_h.compact_blank)
  end

  # Le Playbook (2026-10-24) a ses propres droits : seuls un admin du hub ou un
  # co-auteur du chapitre touchent à une page, seul un admin à un chapitre, et
  # seul un admin restaure ce qui a été supprimé. Les gestes génériques de la
  # spine (corbeille, archive, déplacement…) passent tous par cette porte.
  def garde_du_playbook
    recording = Recording.find_by(id: params[:id])
    return unless recording&.recordable_type&.start_with?("Playbook")

    hub = recording.bucket.hub
    permis = if action_name == "restore"
      Playbook.gestionnaire?(Current.user, hub)
    elsif recording.recordable_type == "PlaybookPage"
      recording.recordable.editable_by?(Current.user)
    else
      Playbook.gestionnaire?(Current.user, hub)
    end
    head :forbidden unless permis
  end

  def playbook_trash_return_path(recording)
    recording.parent ? playbook_chapter_path(recording.parent) : playbook_path
  end

  # T-e — un geste de fin de vie exercé depuis une LIGNE de liste revient à la
  # liste (avec son état de vue : filtre, affichage, déplis), pas au projet.
  # Le chemin est DÉRIVÉ côté serveur (jamais une URL fournie par le client) et
  # gardé par le type : `retour=todoset` sans todoset au-dessus est ignoré.
  def retour_path(recording)
    return nil unless params[:retour] == "todoset"
    # #649 — le nombre de crans dépend du GROUPE : une tâche groupée remonte
    # de trois (groupe, liste, todoset), une non groupée de deux, une liste
    # d'un seul. La marche se fait donc par type, pas par comptage.
    set = recording.ancestor_todoset
    return nil unless set
    todoset_return_path(set, q: params[:q].presence, display: params[:display].presence,
                      completed: params[:completed].presence)
  end

  # Où atterrit l'utilisateur après le geste : sur la chose elle-même quand elle a
  # une page, sinon sur son projet. Même table que l'activité et Hey! (#480) —
  # `message_path` en dur envoyait un document sur une page de message.
  def recording_destination(recording)
    helper = EverythingHelper::DEEP_LINKED_TYPES[recording.recordable_type]
    helper ? send(helper, recording) : project_path(recording.bucket)
  end
end
