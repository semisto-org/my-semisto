module Projects
  # ISC-908 (#1038) — LE FIL D'ACTIVITÉ DE LA PAGE D'UN PROJET.
  #
  # Michael, le 2026-09-02 : « Sous les outils, affiche l'activité complète du projet sous la forme d'un fil d'activité comme sur la page "Activité". C'est exactement la même vue que ce qu'on a sur la page "Activité" globale, mais filtré sur ce projet. »
  #
  # « EXACTEMENT » EST LE CŒUR DE LA DEMANDE, et c'est ce qui gouverne ce
  # contrôleur : il n'écrit rien du fil. Le SQL vient d'`ActivityDays`
  # (`activity_feed_scope`, celle que sert déjà l'écran du hub, avec le filtre
  # projet qu'elle porte déjà), les journées de `build_days`, la pagination
  # d'`EventCursor`, le rendu d'`activity/_days`. Ce qu'il ajoute tient en une
  # ligne — le bucket est celui de l'URL, pas celui d'un menu.
  #
  # LE FAUX AMI : `shared/_activity_feed`, qui sert la page d'un dossier et la
  # fiche de conception, est une LISTE SIMPLE. Ce n'est pas cette vue-là, et la
  # confondre aurait donné un second fil qui ressemble au premier.
  #
  # POURQUOI UN CONTRÔLEUR À PART plutôt qu'une variable de plus dans
  # `ProjectsController#show` : le fil est servi dans un CADRE PARESSEUX. La page
  # du projet rend ses outils sans l'attendre, et la tranche suivante a besoin
  # d'une URL à elle de toute façon (c'est ainsi que le curseur voyage). Deux
  # actions, deux URL, et pas une milliseconde ajoutée au rendu des outils.
  class ActivityController < ApplicationController
    include ActivityDays
    include EventCursor

    before_action :require_hub
    before_action :set_project

    # Le plafond de tranche est CELUI de l'écran du hub, lu chez lui : deux
    # constantes auraient fait deux fils qui se coupent à des endroits différents.
    PAGE_LIMIT = ::ActivityController::PAGE_LIMIT

    # 2026-10-28 (Michael) — L'ESSENTIEL du projet sur une période, contenu par
    # défaut de l'onglet « Activité ».
    #
    # v2 : l'essentiel est refait en React (`/app/projects/:id/activity`, API
    # `GET /api/v1/my/projects/:id/essentials`). Visité en page, cet écran y
    # redirige. Chargé dans le cadre paresseux de la page v1 du projet (en-tête
    # `Turbo-Frame`), il se rend toujours : une redirection y ferait un cadre vide.
    def show
      if request.headers["Turbo-Frame"].blank?
        suite = params.permit(:period).to_h.compact_blank
        return redirect_to [ "/app/projects/#{@project.id}/activity", suite.to_query.presence ].compact.join("?")
      end

      @digest = Reports::ActivityDigest.new(user: Current.user, hub: current_hub,
                                            period: params[:period], project: @project.id)
      render layout: false
    end

    # Le FIL COMPLET, première tranche, rendu dans le même cadre que l'essentiel
    # (« Voir tout le fil »).
    def feed
      charger_la_tranche
      @next_url = @next_cursor && page_project_activity_path(@project, event_cursor_params(@next_cursor))
      render layout: false
    end

    # LA TRANCHE SUIVANTE, dans le cadre paresseux posé par la précédente —
    # exactement le geste de `ActivityController#page`.
    def page
      charger_la_tranche(cursor: true)
      # La première journée de cette tranche est-elle la MÊME que la dernière de
      # la précédente ? Si oui, la vue omet son en-tête : « 2 septembre » deux
      # fois de suite se lirait comme deux journées.
      @continuation = continuation_of?(@days)
      @next_url = @next_cursor && page_project_activity_path(@project, event_cursor_params(@next_cursor))
      @frame_id = "projet-activite-suite-#{params[:cursor_id]}"
      render layout: false
    end

    private

    def charger_la_tranche(cursor: false)
      scope = activity_feed_scope(hub: current_hub, project_id: @project.id)
      scope = after_event_cursor(scope) if cursor
      @events = activity_slice(scope, limit: PAGE_LIMIT)
      @next_cursor = next_event_cursor(@events, PAGE_LIMIT)
      # `fold_ancestors: true` et l'encart de pointage : les deux réglages de
      # l'écran du hub. Le fil du projet est le sien, filtré — pas une variante.
      @days = build_days(@events, fold_ancestors: true,
                         pointages: activity_pointages(@events, @next_cursor, hub: current_hub, project: @project.id))
    end

    # La MÊME garde que `ProjectsController#set_project` : un projet d'un autre
    # hub n'existe pas (`RecordNotFound` → 404), un projet `invite_only` dont on
    # n'est pas membre non plus. Le fil hérite en plus d'`Event.visible_to`, qui
    # reborne en SQL — deux verrous, et aucun ne dispense de l'autre.
    def set_project
      @project = current_hub.projects.find(params[:project_id])
      head :not_found unless visible?(@project)
    end

    def visible?(project)
      return false if project.trashed?

      project.access == "all_access" || project.members.include?(Current.user) || current_membership&.admin?
    end
  end
end
