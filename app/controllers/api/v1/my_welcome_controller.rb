module Api
  module V1
    # v2 : la visite d'accueil d'une nouvelle personne, jumelle de ce que
    # `WelcomeController` sert APRÈS le mot de passe (`#projects` et `#discover`) :
    # ses projets, puis trois découvertes (Nova, les outils d'un projet, les
    # réunions) nourries du réel du hub. Lecture seule.
    #
    # Les trois premières portes (la liste, la confirmation, le mot de passe)
    # restent rendues par Rails : ce sont des pages publiques, sans session.
    #
    # Même garde que l'écran : tant qu'aucun hub n'a allumé l'interrupteur
    # (`WelcomeScreen`), la visite n'existe pas, 404 plat. Ici on lit le hub
    # COURANT de la personne, qui est celui qui l'a accueillie (`session[:hub_id]`
    # posé par `create_password`).
    class MyWelcomeController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        return render_error("not_found", :not_found) unless WelcomeScreen.enabled?(Current.hub)

        user = Current.user
        projects = Project.accessible_to(user, Current.hub).active.where(is_template: false).includes(:pole, :tools).order(:name).to_a
        showcase = projects.max_by { |p| p.tools.count { |t| t.shown?(Current.hub) } } || Current.hub.hq_project

        render json: { my_welcome: {
          person: { id: user.id, name: user.full_name, first_name: user.display_name.to_s.split(/[\s@]+/).first.presence },
          projects: projects.map { |p| project(p) },
          nova: nova(projects.size),
          tools: tools(showcase),
          meeting_types: Current.hub.meeting_types.order(:name).limit(6).map { |t| { id: t.id, name: t.name } }
        } }
      end

      private

      def project(project)
        pole = project.pole
        { id: project.id, name: project.name,
          pole: pole && { label: pole.label, color: DashboardHelper::POLE_HEX[pole.canonical_key] || "#5b5781" } }
      end

      # Ce que Nova sait DANS CE HUB : les savoirs écrits par l'équipe, pas une
      # liste de promesses.
      def nova(projects_count)
        skills = NovaSkill.knowledge.enabled.where(hub_id: [ Current.hub.id, nil ]).order(:title).limit(6).pluck(:title)
        { name: User.nova&.display_name, projects_count: projects_count, skills: skills }
      end

      # Le dock d'un VRAI projet de la personne, avec les noms que le hub a
      # choisis et sans les outils qu'il a éteints.
      def tools(project)
        return { project: nil, items: [] } unless project

        items = project.tools.select { |t| t.shown?(Current.hub) }.sort_by { |t| [ t.position || 0, t.id ] }
        { project: { id: project.id, name: project.name },
          items: items.map { |t| { id: t.id, kind: t.kind, name: t.name.presence || Current.hub.tool_name_for(t.kind) } } }
      end
    end
  end
end
