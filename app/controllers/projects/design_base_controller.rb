module Projects
  # Epic #1014 (ISC-844) — socle des gestes de l'outil « Conception » d'un projet
  # design : passage de phase, porteurs, champs du design.
  #
  # Ces gestes vivaient dans la lentille Conceptio, derrière le grant du même nom.
  # Décision Michael du 2026-09-01 : **l'accès à la conception d'un projet, c'est
  # l'appartenance à ce projet**, et rien d'autre — un étudiant du cursus invité à
  # son exercice fait tout ce que fait le designer, sans grant. Le grant `conceptio`
  # ne gouverne plus que la lentille de coordination.
  #
  # La garde est donc exactement celle de Projecto (`accessible_projects` :
  # admin du hub, projet `all_access`, ou membre du projet) — un non-membre d'un
  # `invite_only` et un projet d'un autre hub tombent tous deux en 404.
  class DesignBaseController < ApplicationController
    include ConceptionEditorRole

    before_action :require_hub
    before_action :set_design

    private

    # #1059 (ISC-949/950) — LA PORTE S'OUVRE À LA COORDINATION, PAS L'ÉCRITURE.
    #
    # `design_coordination_for` rend ce que rendait `accessible_projects` filtré
    # design, PLUS les chantiers qu'un porteur du grant `conceptio` coordonne. La
    # porte ouverte ne donne aucun geste : `ensure_editor!` refuse tout à un
    # non-membre (il est Lecteur d'office), sauf les DEUX gestes de coordination
    # — la prochaine étape et le passage de phase, qui se notent en réunion.
    # Les bornes du scope (hub, `kind: design`, `active`, hors gabarit) sont
    # tenues au MODÈLE : l'API polymorphe contournerait une garde d'ici.
    def set_design
      @design = Project.design_coordination_for(Current.user, current_hub).find(params[:project_id])
    end

    # Un lecteur refusé (ISC-503) rentre sur la page de l'outil, pas dans la
    # lentille : il travaillait dans le projet.
    def default_editor_fallback_path = project_conception_path(@design)

    # ISC-925 (#1050) — LA PAGE DE L'OUTIL, MAILLON DU FIL DES SOUS-PAGES.
    #
    # Le fil d'une sous-page de l'outil (analyse, et bientôt devis, suivi,
    # photos) remonte au projet PUIS à la page de l'outil. On la LIT, on ne
    # l'installe pas : `Projects::ConceptionsController` a raison de la poser
    # (y aller, c'est vouloir dessiner), une sous-page en lecture n'a aucune
    # raison d'équiper un projet. D'où le `nil` quand l'outil n'est pas posé,
    # que `conception_crumbs` sait porter — le fil s'arrête alors au projet
    # plutôt que d'annoncer un maillon qui n'existe pas.
    def conception_recording(design)
      root = design.tools.find_by(kind: "plan")&.root_recording
      root if root&.recordable_type == "Concept"
    end

    # Les gestes lancés depuis les écrans Demandes / Projets de la lentille
    # reviennent à LEUR LISTE, pas à l'outil : le triage se fait en série.
    # Liste blanche — jamais une URL libre.
    def return_location(design)
      { "requests" => conceptio_requests_path, "designs" => conceptio_designs_path,
        "reporting" => project_reporting_path(design) }[params[:return_to]] ||
        project_conception_path(design)
    end
  end
end
