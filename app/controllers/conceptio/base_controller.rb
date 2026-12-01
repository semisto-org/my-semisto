module Conceptio
  # Socle des contrôleurs de la lentille « Design Labs ».
  #
  # #1059 (ISC-948) — LE GRANT `conceptio` EST LE DROIT DE COORDINATION DE
  # L'ÉQUIPE DESIGN. Il ouvrait la lentille sur les seuls projets que son porteur
  # voyait déjà (ISC-236, « la lentille n'est pas une porte dérobée ») ; les 37
  # chantiers du hub étant tous `invite_only`, la réunion opérationnelle regardait
  # trente-sept chantiers à travers onze fenêtres différentes. Depuis la décision
  # de Michael du 2026-09-02, le grant fait VOIR tous les chantiers design du hub
  # — et le droit d'ÉCRIRE reste, lui, l'appartenance au projet (ISC-950).
  #
  # ── CE QUI RESTE ICI, ET POURQUOI SI PEU (epic #1014, ISC-848/849) ─────────
  #
  # Quatre écrans TRANSVERSAUX en héritent, et eux seuls : la racine, Demandes,
  # Projets, Réglages. Tout ce qui était PAR DESIGN a déménagé dans le projet,
  # phase après phase — la fiche et ses gestes (Phase 1), l'analyse (Phase 2),
  # les devis, photos, suivi, plan PDF et exports (Phase 3), l'éditeur et les
  # gestes de son canvas (Phase 4). Ce socle ne porte donc plus que ce dont une
  # LISTE a besoin : le scope de projets et les recordings qu'on y agrège.
  #
  # Ce qui en est parti avec la Phase 4 et où c'est allé : `design_recording!` et
  # `conception_recording` (→ `Conception::BaseController` et
  # `Projects::DesignBaseController`), `return_location` (→
  # `Projects::DesignBaseController`, où vivent les gestes de triage depuis la
  # Phase 1), l'inclusion de `ConceptionEditorRole` et
  # `default_editor_fallback_path` (→ les deux socles ci-dessus : plus aucun
  # écran de la lentille n'écrit sur un design, donc plus aucun n'a de rôle
  # Lecteur à faire respecter).
  class BaseController < InterfaceController
    self.interface_key = "conceptio"

    helper_method :conceptio_tab_count

    private

    # Le compteur d'un onglet, quand l'écran ne l'a pas déjà en main.
    def conceptio_tab_count(key)
      case key
      when :requests then hub_design_projects.design_requests.count
      when :projects then hub_design_projects.design_in_progress.count
      when :interns then current_hub.contacts.people.available_interns.count
      end
    end

    # LA PORTE UNIQUE de la lentille : toutes ses listes en dépendent. La règle
    # vit au MODÈLE (`Project.design_coordination_for`) et pas ici — l'API
    # polymorphe contournerait une garde qui ne vivrait qu'au contrôleur, et
    # c'est le genre de trou qui a déjà mordu ce dépôt.
    def hub_design_projects = Project.design_coordination_for(Current.user, current_hub)

    # #1061 (ISC-959) — CE QUI EST SORTI DES EN-COURS, ET QU'ON DOIT RETROUVER.
    # Même porte que ci-dessus, autre statut : les demandes classées sans suite
    # sont archivées par construction, donc invisibles à `hub_design_projects`.
    # Une information qu'on ne retrouve pas n'est pas conservée.
    def hub_dropped_designs = Project.design_dropped_for(Current.user, current_hub)

    # ISC-948 — LES CHIFFRES DE LA LISTE SE LISENT SUR LE MÊME ENSEMBLE QUE LA
    # LISTE. `visible_recordings` reste borné à l'appartenance : une liste élargie
    # qui s'y adosserait rendrait trente lignes à zéro, ce qui se lit comme un
    # chantier vide — pire que l'absence de ligne. L'isolation reste garantie par
    # le scope de projets lui-même.
    def design_recordings
      Recording.in_hub(current_hub).where(bucket_id: hub_design_projects.select(:id))
    end
  end
end
