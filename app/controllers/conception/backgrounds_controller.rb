module Conception
  # #1325 (ISC-1373/1375) — LES FONDS DE PLAN D'UNE SCÈNE : ajouter, renommer,
  # ordonner, définir par défaut, POSER, supprimer.
  #
  # ── LA FRONTIÈRE, ET POURQUOI ELLE EST ICI ────────────────────────────────
  #
  # Tout ce que ce contrôleur écrit est une DÉCISION DE CONCEPTION : quelles
  # images la scène porte, laquelle fait foi, où chacune se pose. D'où
  # `ensure_editor!` sur chaque geste (ISC-503). Choisir le fond qu'on REGARDE
  # n'est pas de la conception — c'est une préférence de vue, et elle passe par
  # `Conception::LayerPreferencesController`, qui n'exige délibérément aucun rôle
  # d'éditeur. Un lecteur en réunion doit pouvoir basculer entre la vue d'automne
  # et celle de l'été sans pouvoir renommer quoi que ce soit.
  #
  # ── LA VARIANTE `display` SE GÉNÈRE DANS CETTE REQUÊTE ────────────────────
  #
  # `Concept#add_background!` appelle `prepare!`, qui analyse le blob et fabrique
  # `display` AVANT de rendre la main. Mesuré en prod sur une ortho de 72 Mo : sans
  # ça, le premier affichage attendait une minute pendant que la variante se
  # fabriquait sous lui. Celui qui téléverse s'attend à patienter ; celui qui
  # ouvre son plan, non.
  class BackgroundsController < BaseController
    def create
      concept_recording = design_recording!("Concept", params.require(:concept_id))
      return unless ensure_editor!(concept_recording.bucket_id)

      file = params.dig(:background, :image)
      if file.blank?
        return redirect_to project_conception_editor_path(concept_recording.bucket), status: :see_other,
                           alert: t("conceptio.editor.backgrounds.missing_file")
      end

      background = concept_recording.recordable.add_background!(file, name: name_for(file))
      broadcast_conception_change!(concept_recording.bucket_id)
      redirect_to project_conception_editor_path(concept_recording.bucket), status: :see_other,
                  notice: t("conceptio.editor.backgrounds.added", name: background.display_name)
    end

    # Un seul geste pour cinq écritures — c'est la même ligne de liste et le même
    # menu ••• qui les déclenchent. La pose arrive en JSON (autosave du panneau) ;
    # le reste rentre dans l'éditeur avec son message.
    def update
      background = load_background
      design = background.concept.bucket
      return unless ensure_editor!(design.id)

      if (pose = params[:pose]).present?
        background.update_pose!(scale: pose[:scale], dx: pose[:dx], dy: pose[:dy],
                                rotation: pose[:rotation])
        broadcast_conception_change!(design.id)
        return render json: { pose: background.pose_state, rotation: background.rotation.to_f,
                              transform: background.svg_transform }, status: :ok
      end

      notice = apply_setting!(background)
      broadcast_conception_change!(design.id)
      redirect_to project_conception_editor_path(design), status: :see_other, notice: notice
    rescue ActiveRecord::RecordInvalid
      redirect_to project_conception_editor_path(design), status: :see_other,
                  alert: t("conceptio.editor.backgrounds.invalid")
    end

    # Toute suppression confirme (règle Michael) — la confirmation est posée sur le
    # bouton, côté client. Ici on tient l'invariant d'après : le défaut parti, le
    # suivant prend la place ; le dernier parti, la scène redevient « sans fond ».
    def destroy
      background = load_background
      concept = background.concept
      design = concept.bucket
      return unless ensure_editor!(design.id)
      name = background.display_name

      background.destroy!
      concept.reload.reassign_default_background!
      broadcast_conception_change!(design.id)
      redirect_to project_conception_editor_path(design), status: :see_other,
                  notice: t("conceptio.editor.backgrounds.removed", name: name)
    end

    private

    def apply_setting!(background)
      # L'orientation : un cliché de drone est pris au cap du vol, la scène est
      # nord-haut. C'est l'image qu'on tourne pour rejoindre la scène, jamais
      # l'inverse — et depuis #1325 chaque fond porte la sienne.
      if (rotation = params.dig(:background, :rotation)).present?
        background.rotate!(degrees: rotation)
        return t("flash.concepts.rotated")
      end
      if params[:reset_pose].present?
        background.reset_pose!
        return t("conceptio.editor.backgrounds.pose_reset", name: background.display_name)
      end
      if params[:make_default].present?
        background.concept.update!(default_background: background)
        return t("conceptio.editor.backgrounds.made_default", name: background.display_name)
      end
      if (move = params[:move]).present?
        background.move!(move)
        return t("conceptio.editor.backgrounds.reordered", name: background.display_name)
      end

      background.rename!(params.require(:background).require(:name))
      t("conceptio.editor.backgrounds.renamed", name: background.display_name)
    end

    # Le fond est cherché DANS les scènes que l'on coordonne — jamais par
    # `ConceptBackground.find`, qui ouvrirait les fonds de tous les hubs à qui
    # devine un identifiant (aucune fuite inter-hubs).
    def load_background
      concepts = design_recordings.active.where(recordable_type: "Concept").select(:recordable_id)
      ConceptBackground.where(concept_id: concepts).find(params[:id])
    end

    # Le nom pré-rempli : celui du fichier, sans son extension. La date EXIF du vol
    # n'est lisible qu'APRÈS l'analyse du blob — on ne la devine pas ici, le
    # renommage d'un clic est à côté dans le menu •••.
    def name_for(file)
      base = File.basename(file.original_filename.to_s, ".*").tr("_-", "  ").squish
      base.presence || t("conceptio.editor.backgrounds.untitled")
    end
  end
end
