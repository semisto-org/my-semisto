module Conception
  # 7b.4-V1 T7a (ISC-501) — les commentaires ancrés au plan : pose à l'outil
  # (POST du canvas), fil dans le panneau (frame `cn-selection` — le fil de
  # réponses est la spine standard), résoudre/rouvrir, liste filtrée
  # Ouverts/Résolus/Les miens. `visit` est la page canonique (recherche,
  # emails de mention) : elle rouvre l'éditeur, fil affiché.
  class AnnotationsController < BaseController
    # Liste filtrée (frame) — compteur du bouton « Commentaires ».
    def index
      design = hub_design_projects.find(params.require(:design_id))
      @filter = %w[open resolved mine].include?(params[:filter]) ? params[:filter] : "open"
      scope = design.recordings.active.where(recordable_type: "Annotation").preload(:recordable, :creator)
      @annotations = case @filter
      when "resolved" then scope.select { |r| r.recordable.resolved? }
      when "mine" then scope.select { |r| r.creator_id == Current.user.id }
      else scope.reject { |r| r.recordable.resolved? }
      end.sort_by(&:id).reverse
      @design = design
      render partial: "projects/conception_editors/annotations_list", layout: false
    end

    # Le fil (frame) : corps, réponses spine, composeur, résoudre/rouvrir.
    def show
      @annotation = design_recording!("Annotation", params[:id])
      @comments = @annotation.children.active.where(recordable_type: "Comment")
                             .preload(:recordable, :creator).order(:created_at)
      render partial: "projects/conception_editors/annotation_thread", layout: false
    end

    # La page canonique — rouvre l'éditeur, fil affiché (recentrage au connect).
    def visit
      recording = design_recording!("Annotation", params[:id])
      redirect_to project_conception_editor_path(recording.bucket, annotation: recording.id)
    end

    def create
      concept = design_recording!("Concept", params.require(:concept_id))
      # #1059 (ISC-950) — `ensure_project_member!` et non `ensure_editor!` : le
      # rôle Lecteur d'ISC-503 est un choix de MEMBRE, et un lecteur annote et
      # commente (ISC-501, prouvé par `conceptio_roles_test`). Le coordinateur
      # non-membre, lui, n'écrit rien sur le chantier d'un autre.
      return unless ensure_project_member!(concept.bucket_id)

      recording = Recording.compose!(
        bucket: concept.bucket, creator: Current.user, parent: concept,
        recordable: Annotation.new(body: params.require(:annotation)[:body],
                                   x: params[:annotation][:x].to_f, y: params[:annotation][:y].to_f),
        title: nil
      )
      recording.record_event!(actor: Current.user, action: "created")
      broadcast_conception_change!(concept.bucket_id)
      # #1384 (ISC-1482) — en JSON, le fil s'ouvre dans le panneau SANS le
      # recentrage de `?annotation=` : poser un commentaire ne bouge pas la vue.
      canvas_created(recording, redirect: project_conception_editor_path(concept.bucket, annotation: recording.id),
                                url: conception_annotation_path(recording),
                                notice: t("conceptio.editor.annotations.created"))
    rescue ActiveRecord::RecordInvalid
      canvas_refused(redirect: project_conception_editor_path(concept.bucket),
                     alert: t("conceptio.editor.annotations.invalid"))
    end

    # Résoudre / rouvrir — résolu = retiré du plan, conservé aux archives.
    def update
      recording = design_recording!("Annotation", params[:id])
      return unless ensure_project_member!(recording.bucket_id)

      resolved = params.require(:annotation)[:resolved] == "true"
      recording.recordable.update!(resolved: resolved)
      recording.record_event!(actor: Current.user, action: resolved ? "resolved" : "reopened")
      broadcast_conception_change!(recording.bucket_id)
      redirect_to project_conception_editor_path(recording.bucket, annotation: (recording.id unless resolved)),
                  notice: t(resolved ? "conceptio.editor.annotations.resolved" : "conceptio.editor.annotations.reopened")
    end
  end
end
