module Conception
  # 7b.4-V1 T2 — création et édition des patches depuis le canvas. Les invariants
  # (polygone valide, item du même projet, unicité) vivent sur les modèles et la
  # spine ; ici, seulement la visibilité et la traduction HTTP.
  class PatchesController < BaseController
    # Le panneau de sélection (frame) — identité, mesures, composition, coupe.
    # C'est la réponse canonique de TOUTES les mutations de composition : le
    # frame `cn-selection` s'y recharge après ajout, stepper, statut ou retrait.
    def show
      @patch = design_recording!("Patch", params[:id])
      items = @patch.children.active.where(recordable_type: "PatchItem")
                    .preload(recordable: :palette_item).sort_by(&:id)
      availability = NurseryAvailability.for(items.map { |r| r.recordable.palette_item }, hub: current_hub)
      alerts = ConceptAlerts.new(concept: @patch.parent.recordable, patches: [ @patch ],
                                 items_by_patch: { @patch.id => items }, availability: availability)
      # T6 — compteur « placés {p}/{n} » par ligne : les marqueurs enfants du patch.
      placed = @patch.children.active.where(recordable_type: "PlantMarker")
                     .preload(:recordable).group_by { |r| r.recordable.palette_item_id }
                     .transform_values(&:size)
      # `palette_empty` : l'état vide de la zone de dépôt doit pouvoir DIRE que la
      # palette du projet est vide (voir le partial). Le panneau arrive par ce
      # frame et n'a aucun des ivars de l'éditeur — l'information voyage donc en
      # local, explicitement.
      palette_empty = @patch.bucket.recordings.active.where(recordable_type: "PaletteItem")
                            .preload(:recordable).none? { |r| !r.recordable.discarded? }
      render partial: "projects/conception_editors/selection",
             locals: { patch: @patch, items: items, alerts: alerts, placed: placed,
                       palette_empty: palette_empty }, layout: false
    end

    def create
      concept = design_recording!("Concept", params.require(:concept_id))
      return unless ensure_editor!(concept.bucket_id)
      recording = Recording.compose!(
        bucket: concept.bucket, creator: Current.user, parent: concept,
        recordable: Patch.new(name: default_name(concept), vertices: vertices_param),
        title: nil
      )
      recording.record_event!(actor: Current.user, action: "created")
      broadcast_conception_change!(concept.bucket_id)
      # #1384 (ISC-1482) — en JSON, le client sélectionne lui-même le patch
      # tracé (panneau ouvert, poignées posées) sans recharger la page.
      canvas_created(recording, redirect: project_conception_editor_path(concept.bucket, selected: recording.id),
                                notice: t("conceptio.editor.toasts.patch_created"))
    rescue ActiveRecord::RecordInvalid
      canvas_refused(redirect: project_conception_editor_path(concept.bucket),
                     alert: t("conceptio.editor.toasts.invalid_shape"))
    end

    def update
      recording = design_recording!("Patch", params[:id])
      return unless ensure_editor!(recording.bucket_id)
      patch = recording.recordable
      # Pas de strong params sur `vertices` : un tableau de tableaux ne passe pas
      # `permit` — l'extraction est explicite, la validation vit au modèle.
      raw = params.require(:patch)
      attrs = raw.permit(:name, :state, :color).to_h.compact_blank
      attrs[:vertices] = vertices_param if raw[:vertices].present?
      patch.update!(attrs)
      recording.update!(title: patch.name) if attrs[:name].present?
      broadcast_conception_change!(recording.bucket_id)

      respond_to do |format|
        # Le drag de sommets enregistre en silence (autosave) ; les formulaires
        # du panneau repassent par la page.
        format.json { head :ok }
        format.html { redirect_to_canvas(recording.parent, selected: recording.id) }
      end
    rescue ActiveRecord::RecordInvalid
      respond_to do |format|
        format.json { head :unprocessable_content }
        format.html { redirect_to_canvas(recording.parent, alert: t("conceptio.editor.toasts.invalid_shape")) }
      end
    end

    # ISC-569 — une zone tracée par erreur se retire. Le geste manquait : un
    # polygone posé d'un clic de trop restait pour toujours, à compter dans les
    # KPI, à alerter dans le moteur et à partir dans les exports. Corbeille de
    # spine (récupérable, tracée) et non destruction, et EN BLOC : la
    # composition et les plants placés partent avec la zone.
    def destroy
      recording = design_recording!("Patch", params[:id])
      return unless ensure_editor!(recording.bucket_id)
      concept = recording.parent
      recording.trash! # `Patch.trashes_children?` — la composition et les plants suivent
      recording.record_event!(actor: Current.user, action: "trashed")
      broadcast_conception_change!(recording.bucket_id)
      # `see_other` : la réponse à un DELETE doit renvoyer vers un GET, sinon
      # Turbo rejoue la méthode sur la redirection.
      redirect_to_canvas(concept, status: :see_other,
                                  notice: t("conceptio.editor.toasts.patch_trashed", name: recording.title))
    end

    private

    def vertices_param
      raw = params[:patch].is_a?(ActionController::Parameters) ? params[:patch][:vertices] : nil
      raw = JSON.parse(raw) if raw.is_a?(String)
      Array(raw).map { |p| [ p[0].to_f, p[1].to_f ] }
    end

    def default_name(_concept)
      t("conceptio.editor.default_patch_name")
    end

    def redirect_to_canvas(concept, selected: nil, **flash)
      design = concept.bucket
      redirect_to project_conception_editor_path(design, selected: selected), **flash
    end
  end
end
