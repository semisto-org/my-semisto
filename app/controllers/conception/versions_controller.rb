module Conception
  # 7b.4-V1 T7c (ISC-504, D9) — les versions du plan : timeline (frame),
  # sauvegarde nommée (nom pré-rempli, note), renommage, restauration avec
  # FILET (l'état courant devient une version auto « Avant restauration »
  # AVANT toute application — rien n'est perdu). Tout derrière le rôle
  # éditeur, sauf la consultation de la timeline.
  class VersionsController < BaseController
    def index
      @design = hub_design_projects.find(params.require(:design_id))
      concept = concept_recording_of(@design)
      @versions = concept.children.active.where(recordable_type: "DesignVersion")
                         .preload(:recordable, :creator).order(created_at: :desc, id: :desc)
      # #1326 — la publication du design voyage avec la timeline : c'est elle qui
      # dit QUELLE version est en ligne, et à quelle adresse.
      publication = concept.children.active.where(recordable_type: "PlanPublication")
                           .preload(:recordable).order(created_at: :desc).first&.recordable
      render partial: "projects/conception_editors/versions_timeline",
             locals: { design: @design, versions: @versions, publication: publication }, layout: false
    end

    def create
      design = hub_design_projects.find(params.require(:design_id))
      return unless ensure_editor!(design.id)
      concept = concept_recording_of(design)
      DesignVersion.capture!(concept, kind: "named",
                                      name: params.dig(:design_version, :name).presence || default_name,
                                      note: params.dig(:design_version, :note).presence, creator: Current.user)
      redirect_to project_conception_editor_path(design), notice: t("conceptio.editor.versions.created")
    end

    def update
      recording = design_recording!("DesignVersion", params[:id])
      return unless ensure_editor!(recording.bucket_id)
      recording.update!(title: params.require(:design_version)[:name].presence || recording.title)
      redirect_to conception_versions_path(design_id: recording.bucket_id), status: :see_other
    end

    # Restauration en 2 temps, dans UNE transaction de geste : le filet
    # d'abord (version auto de l'état courant), puis l'application pour tous.
    def restore
      recording = design_recording!("DesignVersion", params[:id])
      return unless ensure_editor!(recording.bucket_id)
      design = recording.bucket
      concept = concept_recording_of(design)

      # Le filet puis l'application : `DesignVersion#restaurer!`, partagé avec l'API.
      recording.recordable.restaurer!(concept, actor: Current.user,
                                               filet_name: t("conceptio.editor.versions.before_restore_name",
                                                             date: l(Time.current, format: :short)))
      broadcast_conception_change!(design.id, kind: "restored", payload: { "name" => recording.title, "by" => Current.user.display_name })
      redirect_to project_conception_editor_path(design), notice: t("conceptio.editor.versions.restored", name: recording.title)
    end

    private

    # `concept_recording_of` vit au socle (`Conception::BaseController`) depuis la
    # Phase 4 : trois contrôleurs du canvas résolvent la scène depuis un design.

    def default_name
      t("conceptio.editor.versions.default_name", date: l(Date.current, format: :long))
    end
  end
end
