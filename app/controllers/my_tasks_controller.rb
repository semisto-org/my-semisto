class MyTasksController < ApplicationController
  before_action :require_hub

  def index
    # L'écran React « Mes tâches » (`/app/my/tasks`) remplace cette page ; `?ancienne=1` et la prise d'identité la gardent
    # servie (bancs, sondes des lentilles). Le filtre `q` s'emporte borné ; `completed=1` ouvre la vue « Terminées ».
    return if redirige_ecran_du_hub_vers_react(q: filtre_emporte)

    charger_mes_taches
  end

  # #784 — LA POPUP. Chez eux, l'onglet « My tasks » de la barre du bas n'ouvre
  # pas un petit panneau : il ouvre un overlay large qui contient l'ÉCRAN
  # COMPLET — onglets, filtre, bascule de l'email hebdo, « À suivre », les
  # tâches groupées projet → liste, et le lien vers les terminées. On y travaille
  # sans jamais quitter la page où l'on était.
  #
  # La popup et la page pleine partagent leurs partials : deux implémentations du
  # même écran divergeraient au premier changement — c'est déjà la raison d'être
  # de `MyTasksQuery`.
  def popup
    @onglet = params[:tab] == "assigned" ? :assigned : :mine
    @onglet == :assigned ? charger_confiees : charger_mes_taches
    render layout: false
  end

  # « Stuff I've assigned » — leur second onglet, relevé le 2026-08-02 :
  # « To-dos and cards that you assign to others will show up here. »
  #
  # C'est le miroir de « Mes tâches » : là ce qu'on m'a confié, ici ce que j'ai
  # confié. Sans cet écran, déléguer se termine par un oubli — rien ne rappelle
  # ce qui est parti chez quelqu'un d'autre.
  def assigned
    return if redirige_ecran_du_hub_vers_react(q: filtre_emporte)

    charger_confiees
  end

  # La bascule ↑ — depuis « Mes tâches » comme depuis le panneau.
  def toggle_up_next
    recording = visible_recordings.find(params[:id])
    UpNextItem.toggle!(user: Current.user, recording: recording)
    # #784 — depuis la POPUP, la flèche ne doit pas la fermer : on revient sur le
    # contenu de la popup, que Turbo remet dans le frame. `redirect_back` y
    # renverrait sur la page de fond, qui ne porte pas ce frame.
    return redirect_to my_tasks_popup_path(retour_popup) if params[:popup].present?

    redirect_back fallback_location: my_tasks_path
  end

  # #884 — ARCHIVER une tâche depuis « Mes tâches ». Michael, 2026-08-24 : « au
  # clic, la tâche doit être archivée et elle disparaît de la liste, mais
  # l'utilisateur reste dans le panel "Mes tâches" ».
  #
  # `Recording#archive!` et RIEN D'AUTRE : le mécanisme existe sur la spine
  # (`status: "archived"` + `archived_at`), avec son `restore!` en face. Un second
  # archivage écrit ici divergerait du premier, et une tâche archivée par ce
  # chemin-là ne se retrouverait pas dans les archives du projet.
  #
  # Le RETOUR est le point délicat, et c'est le même que celui de la flèche ↑ :
  # `redirect_back` ramènerait la page de FOND, qui ne porte pas le frame de la
  # popup — la modale se viderait sous les doigts. #784 a déjà payé ce défaut.
  def archive
    recording = visible_recordings.find(params[:id])
    recording.archive!
    return redirect_to my_tasks_popup_path(retour_popup) if params[:popup].present?

    redirect_back fallback_location: my_tasks_path
  end

  # 2026-10-27 (Michael) — LA CRÉATION RAPIDE : un titre, et l'une des trois
  # destinations de `QuickTask` (to-do dans un projet, point pour une réunion à
  # venir, rappel à soi). Le formulaire vit DANS la popup : comme la flèche ↑,
  # on revient sur son contenu, pas sur la page de fond — et le formulaire se
  # rouvre avec la même destination, pour noter en rafale.
  def create
    @quick = QuickTask.new(user: Current.user, hub: current_hub, **quick_params)
    if @quick.save
      reprise = reprise_de(@quick)
      if params[:popup].present?
        # La popup n'a pas de layout, donc pas de toast : elle rend elle-même
        # son compte rendu, lien compris (`my_tasks/_quick_add`).
        flash[:quick_task] = compte_rendu(@quick)
        return redirect_to my_tasks_popup_path(retour_popup.merge(reprise))
      end

      redirect_to my_tasks_path(reprise), notice: compte_rendu(@quick)["text"]
    else
      @onglet = :mine
      charger_mes_taches
      return render(:popup, layout: false, status: :unprocessable_content) if params[:popup].present?

      render :index, status: :unprocessable_content
    end
  end

  # 2026-10-28 — DÉPLACER une to-do vers une autre liste ou un autre projet
  # (`TaskMove`). Même retour que la flèche ↑ : depuis la popup, son contenu.
  def move
    recording = visible_recordings.find(params[:id])
    liste = TaskMove.new(user: Current.user, hub: current_hub).move_todo!(recording, params[:destination])
    revenir_apres_deplacement(t("my_tasks.move.done", place: TaskMove.label_for(liste)), todo_path(recording))
  rescue TaskMove::Refused, Project::ReadOnlyAccess, ArgumentError
    revenir_apres_deplacement(t("my_tasks.move.refused"), nil, refus: true)
  end

  private

  # Le filtre de la page v1, tel que l'écran React le lit : un texte court, ou rien (jamais un tableau forgé).
  def filtre_emporte = (params[:q].is_a?(String) ? params[:q].strip.first(100).presence : nil)

  def revenir_apres_deplacement(texte, chemin, refus: false)
    flash[:task_moved] = { "text" => texte, "path" => chemin, "refused" => refus }.compact
    return redirect_to my_tasks_popup_path(retour_popup) if params[:popup].present?

    redirect_to my_tasks_path(retour_popup.except(:tab))
  end

  def quick_params
    params.fetch(:quick_task, {}).permit(:title, :destination, :due_on, :project_id, :schedule_entry_id).to_h.symbolize_keys
  end

  # Ce que l'écran dit après coup — et ce qu'il garde pour la ligne suivante :
  # la même destination, le même projet ou la même réunion.
  def compte_rendu(quick)
    texte, chemin =
      case quick.destination
      when "project"
        [ t("my_tasks.quick.done_project", project: quick.project.name), todo_path(quick.result) ]
      when "meeting"
        entree = quick.meeting
        cle = quick.result.is_a?(AgendaItem) ? "done_agenda_item" : "done_proposal"
        [ t("my_tasks.quick.#{cle}", meeting: entree.recording.title,
            date: l(entree.starts_at.to_date, format: "%-d %b")), schedule_entry_path(entree.recording) ]
      else
        [ t("my_tasks.quick.done_reminder"), nil ]
      end
    { "text" => texte, "path" => chemin }.compact
  end

  # La ligne suivante part réglée comme celle-ci : même destination, même
  # projet, même réunion. Voyage dans l'URL du retour (`quick_*`).
  def reprise_de(quick)
    { quick_destination: quick.destination, quick_project_id: quick.project_id,
      quick_schedule_entry_id: quick.schedule_entry_id }.compact
  end

  # Ce que la popup doit reconduire pour revenir exactement où l'on était :
  # l'onglet, le filtre, et le dépli des tâches terminées.
  def retour_popup
    { tab: params[:tab].presence, q: params[:q].presence, completed: params[:completed].presence }.compact
  end

  # « Mes tâches » — le contenu partagé par la page pleine et par la popup.
  def charger_mes_taches
    @q = params[:q].to_s.strip
    recs = filtrer(travail_assigne)

    # « Up Next » — leur zone de priorités, relevée le 2026-08-02 : « Click the
    # arrow ↑ next to a task to move it here. » C'est une liste CHOISIE, pas un
    # tri.
    @up_next = filtrer(UpNextItem.recordings_for(Current.user, current_hub))
    a_suivre = @up_next.map(&:id).to_set
    @recordings = recs.reject { |r| a_suivre.include?(r.id) }

    # #784 — GROUPEMENT PROJET → LISTE, celui de Basecamp. Le groupement par
    # échéance (`overdue`/`today`/`upcoming`/`no_date`) disparaît : question de
    # parité ouverte, donc on fait comme eux. L'échéance ne disparaît pas pour
    # autant — elle reste sur la LIGNE, en rouge quand elle est dépassée, ce qui
    # est plus utile qu'un titre de groupe (on lit la date de CETTE tâche-là).
    @groupes = grouper(@recordings)
    @groupes_a_suivre = grouper(@up_next)
    rappels = PersonalReminder.for_owner(Current.user, current_hub).preload(:saved_message)
    @rappels = filtrer_rappels(rappels.open.ordered.to_a)
    @quick ||= QuickTask.new(user: Current.user, hub: current_hub, **reprise_du_formulaire)
    charger_terminees if params[:completed] == "1"
  end

  # « Show my completed tasks… » — déplié seulement sur demande : c'est un lien
  # dans leur écran, pas une section permanente. La définition de « terminée »
  # vit dans `MyTasksQuery`, jamais ici.
  def charger_terminees
    @completed = filtrer(MyTasksQuery.new(Current.user, current_hub).completed_recordings)
    @groupes_completed = grouper(@completed)
    @rappels_termines = filtrer_rappels(PersonalReminder.for_owner(Current.user, current_hub).preload(:saved_message).completed
                                                         .order(completed_at: :desc).limit(MyTasksQuery::COMPLETED_LIMIT).to_a)
  end

  def charger_confiees
    @q = params[:q].to_s.strip
    requete = MyTasksQuery.new(Current.user, current_hub)
    paires = filtrer_paires(requete.delegated_pairs)

    # Groupé par personne : la question qu'on se pose devant cet écran est
    # « qu'est-ce que j'attends d'Untel ? », pas « qu'est-ce qui traîne ».
    @par_personne = par_personne(paires) { |r| [ r.recordable.due_on ? 0 : 1, r.recordable.due_on || Date.current ] }
    @total = paires.size
    charger_confiees_terminees(requete) if params[:completed] == "1"
  end

  # ISC-881 — le dépliant des terminées de « Ce que j'ai confié », le MÊME geste
  # que celui de « Mes tâches » : `params[:completed] == "1"`, replié par défaut.
  # Sans lui, l'écran écartait les tâches faites EN SILENCE — celui qui regarde
  # ne pouvait savoir ni s'il voyait tout, ni si ce qu'il avait confié avait
  # avancé, alors que c'est précisément l'information qu'on vient y chercher.
  #
  # La plus récemment achevée en tête : c'est la nouvelle du jour, pas la plus
  # ancienne. La définition de « terminé » reste dans `MyTasksQuery`.
  def charger_confiees_terminees(requete)
    @confiees_terminees = filtrer_paires(requete.completed_delegated_pairs)
    @par_personne_terminees = par_personne(@confiees_terminees) { |r| -(r.recordable.completed_at&.to_i || 0) }
  end

  # Le filtre porte AUSSI sur la personne : la question posée à cet écran est
  # « qu'est-ce que j'attends de Louis ? », et son nom est le titre du groupe.
  def filtrer_paires(paires)
    return paires if @q.blank?
    paires.select { |personne, r| correspond?(r) || contient?(personne.display_name) }
  end

  def par_personne(paires, &tri)
    paires.group_by { |personne, _| personne }
          .transform_values { |couples| couples.map(&:last).sort_by(&tri) }
          .sort_by { |personne, _| personne.display_name.to_s }
  end

  # Projet → sous-groupe → tâches. Le sous-groupe nomme l'ENDROIT exact de la
  # tâche : sa liste pour une to-do, « Table de cartes : <colonne> » pour une
  # carte. Un titre de projet seul ne dit pas où aller la chercher.
  def grouper(recordings)
    recordings.group_by { |r| r.bucket }
              .sort_by { |projet, _| projet.name.to_s.downcase }
              .map do |projet, dedans|
                sous = dedans.group_by { |r| sous_groupe(r) }
                             .sort_by { |libelle, _| libelle.to_s.downcase }
                             .map { |libelle, lignes| [ libelle, lignes.sort_by { |r| [ r.recordable.due_on ? 0 : 1, r.recordable.due_on || Date.current ] } ] }
                [ projet, sous ]
              end
  end

  def sous_groupe(recording)
    if recording.recordable_type == "Card"
      t("ui.my_tasks_card_table", colonne: recording.recordable.column&.display_name.to_s)
    else
      recording.ancestor_todolist&.title.presence || t("ui.my_tasks_sans_liste")
    end
  end

  # Le « Filter… » de leur barre d'onglets. C'est un filtre de VUE — il réduit ce
  # que l'écran montre, il ne cherche pas dans le hub. Il porte sur ce qui est
  # ÉCRIT SUR LA LIGNE : le titre et le projet. Filtrer sur autre chose que ce
  # qu'on lit fait disparaître des lignes sans raison visible.
  def filtrer(recordings)
    return recordings if @q.blank?
    recordings.select { |r| correspond?(r) }
  end

  def filtrer_rappels(rappels)
    return rappels if @q.blank?
    rappels.select { |r| contient?(r.title) }
  end

  # Après une création, le formulaire se rouvre réglé comme on l'a laissé.
  def reprise_du_formulaire
    { destination: params[:quick_destination].presence_in(QuickTask::DESTINATIONS),
      project_id: params[:quick_project_id].presence, schedule_entry_id: params[:quick_schedule_entry_id].presence }.compact
  end

  def correspond?(recording)
    contient?(recording.title) || contient?(recording.bucket&.name)
  end

  # Personne ne tape « clôture » dans un champ de filtre : on tape « cloture ».
  def contient?(texte)
    I18n.transliterate(texte.to_s).downcase.include?(I18n.transliterate(@q).downcase)
  end

  # La même requête que l'email hebdomadaire — un seul endroit où se trouve la
  # définition de « mon travail ouvert ».
  def travail_assigne = MyTasksQuery.new(Current.user, current_hub).open_recordings
end
