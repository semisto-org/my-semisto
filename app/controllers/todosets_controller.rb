class TodosetsController < ApplicationController
  before_action :require_hub

  # « View as » de Basecamp : En liste / En cartes. ISC-888 (2026-09-02) — le
  # sélecteur a quitté l'en-tête sur décision de Michael, et « cards » est en
  # SOMMEIL : la constante reste pour dire ce qui existe et ce qui dort, le
  # partiel `todosets/_cards` aussi, mais `show` ne sert plus que « list ».
  DISPLAYS = %w[list cards].freeze

  def show
    @todoset = visible_recording!("Todoset", params[:id])
    # 2026-10-28 — la matière de l'écran vit dans `TodosetBoard`, que la lentille
    # Academy › Tâches emprunte aussi : listes, tâches libres, listes terminées,
    # décomptes des pastilles. Le filtre « Filter… » de Basecamp y passe par `q`.
    # #792 — « Afficher les listes terminées » est retenu par personne et par outil.
    # ISC-888 — UNE SEULE VUE (« list ») : la vue en cartes dort, `?display=cards`
    # ne la réveille pas (`assign_to` pose `@display`).
    # Un `q[]=…` forgé n'est pas un filtre : seul un texte l'est.
    @q = (params[:q].strip.presence if params[:q].is_a?(String))
    # PR « racines d'outil » : la racine Tâches est l'écran React (le filtre voyage) ; la v1 reste servie en `?ancienne=1`,
    # pour un second outil Tâches, une session Academy, un gabarit, un outil masqué, la prise d'identité et un cadre Turbo.
    return if redirige_outil_vers_react(@todoset, q: @q)

    @show_completed_lists = remembered_completed_lists
    TodosetBoard.new(@todoset, q: @q, show_completed_lists: @show_completed_lists).assign_to(self)
  end

  # ISC-889 — « Déplacer… » du ••• DE LA PAGE. Ce que le geste emmène est dit à
  # l'écran avant d'être commis (« les N listes de cet outil… ») ; la règle, elle,
  # vit au modèle (`Recording#move_tool_contents_to!`), comme tous les
  # déplacements de la spine.
  def move
    todoset = visible_recording!("Todoset", params[:id])
    target = current_hub.projects.find(params[:target_project_id])
    todoset.move_tool_contents_to!(target, actor: Current.user)
    arrivee = target.tools.find_by(kind: "todoset")&.root_recording
    redirect_to(arrivee ? todoset_path(arrivee) : todoset_path(todoset),
                notice: t("flash.todosets.moved", target: target.name))
  end

  private

  # Même patron que le dépli des listes terminées : la préférence est retenue PAR
  # PERSONNE ET PAR OUTIL — deux todosets n'ont pas la même densité de travail
  # fini, et un réglage global aurait été faux pour l'un des deux.
  def remembered_completed_lists
    key = "todoset:#{@todoset.id}:completed_lists"
    if %w[0 1].include?(params[:completed_lists])
      Current.user.remember_view_preference!(key, params[:completed_lists])
      params[:completed_lists] == "1"
    else
      Current.user.view_preference(key) == "1"
    end
  end
end
