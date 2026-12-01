module Projects
  # #1061 (ISC-958) — CLASSER UNE DEMANDE SANS SUITE, ET LA REPRENDRE.
  #
  # Le geste archive le projet APRÈS avoir écrit ce qu'on garde : le motif, la
  # note interne et la date. Il sort alors des deux listes en-cours sans une
  # ligne de plus — `design_coordination_for` filtre déjà `status: active`.
  #
  # Deux bornes, tenues au MODÈLE (`Project#drop_design!`) et pas ici : seul un
  # projet `design` se classe, et seulement depuis une phase de DEMANDE. Un PATCH
  # forgé par l'API polymorphe tombe donc sur la même règle que l'écran.
  #
  # SILENCIEUX PAR DÉCISION : aucun email ne part. « Si Michael veut un jour
  # écrire ce message, il choisira les mots — ce n'est pas un effet de bord d'un
  # geste de rangement. »
  #
  # GARDE — `ensure_coordination_editor!`, comme la veille et le passage de
  # phase : le triage se fait en réunion, sur l'écran « Demandes », par des gens
  # qui ne sont membres d'aucun des trente-sept chantiers.
  class DesignOutcomesController < DesignBaseController
    def create
      return unless ensure_coordination_editor!(@design.id)

      @design.drop_design!(outcome: params.require(:project)[:design_outcome],
                           note: params.dig(:project, :design_outcome_note))
      redirect_to apres_classement, notice: t("conceptio.outcome.done"), status: :see_other
    rescue Project::DesignNotARequest, ActiveRecord::RecordInvalid => e
      redirect_to return_location(@design), alert: e.message, status: :see_other
    end

    def destroy
      return unless ensure_coordination_editor!(@design.id)

      @design.resume_design!
      redirect_to conceptio_requests_path, notice: t("conceptio.outcome.resumed"), status: :see_other
    end

    private

    # « Reprendre » agit sur un projet ARCHIVÉ : la porte de lecture par défaut
    # (`design_coordination_for`, bornée `active`) ne le voit pas. Même porte,
    # autre statut — jamais un scope plus large.
    def set_design
      return super unless action_name == "destroy"

      @design = Project.design_dropped_for(Current.user, current_hub).find(params[:project_id])
    end

    # OÙ L'ON ATTERRIT QUAND LE PROJET VIENT DE SORTIR DES EN-COURS. Ni la fiche
    # (`return_location` par défaut) ni la liste dont il vient ne le montrent
    # plus : la page de l'outil « Conception » répondrait 404 sur un projet
    # archivé, et atterrir sur un 404 après un geste réussi se lit comme un
    # échec. On va donc là où le projet EST désormais — la section « Classées
    # sans suite » de l'écran « Demandes » — sauf pour qui n'a pas la lentille :
    # un membre du projet sans le grant `conceptio` rentre dans son projet, dont
    # la page reste ouverte (archivé n'est pas à la corbeille).
    def apres_classement
      Current.user&.granted?("conceptio", hub: current_hub) ? conceptio_requests_path : project_path(@design)
    end
  end
end
