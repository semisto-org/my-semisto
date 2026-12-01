module Conception
  # ISC-602/605 — les calques de croquis de la scène : création, renommage,
  # remplacement des traits (autosave JSON du canvas) et retrait (corbeille
  # spine, confirmé côté client — toute suppression confirme).
  #
  # ISC-608 — l'autosave d'un trait diffuse la mutation AVEC son auteur : les
  # autres sessions rafraîchissent leurs calques, l'auteur — qui a déjà le
  # trait sous les yeux — n'est pas dérangé en plein geste.
  class SketchLayersController < BaseController
    # #751 — REJEU IDEMPOTENT. Un calque né hors ligne arrive avec l'UUID que le
    # navigateur lui a donné (`client_uid`). Rejouer sa création deux fois est
    # NORMAL — l'événement `online` peut tomber pendant que l'app se rouvre, et
    # une réponse peut se perdre au retour. On reconnaît alors l'UUID et on rend
    # le calque déjà composé : jamais de doublon, et la file peut réessayer sans
    # se demander si le coup précédent est passé.
    def create
      concept = design_recording!("Concept", params.require(:concept_id))
      return unless ensure_editor!(concept.bucket_id)

      if (uid = params[:client_uid].presence) && (existing = replayed_layer(uid))
        # Même UUID sur un AUTRE concept : ce n'est pas un rejeu, c'est une
        # collision (ou un client qui recycle ses identifiants). On refuse
        # plutôt que d'écrire au mauvais endroit.
        return head :conflict unless existing.parent_id == concept.id
        return render json: { id: existing.id, name: existing.recordable.name }, status: :ok
      end

      layer = SketchLayer.new(name: params[:name].presence || default_name, client_uid: uid)
      recording = Recording.compose!(
        bucket: concept.bucket, creator: Current.user, parent: concept,
        recordable: layer, title: layer.display_label
      )
      recording.record_event!(actor: Current.user, action: "created")
      broadcast_conception_change!(concept.bucket_id)
      render json: { id: recording.id, name: layer.name }, status: :created
    rescue ActiveRecord::RecordNotUnique
      # Deux rejeux concurrents ont franchi la lecture ensemble : l'index unique
      # tranche, et le perdant relit le gagnant.
      existing = replayed_layer(params[:client_uid])
      raise if existing.nil?
      render json: { id: existing.id, name: existing.recordable.name }, status: :ok
    end

    def update
      recording = design_recording!("SketchLayer", params[:id])
      return unless ensure_editor!(recording.bucket_id)
      layer = recording.recordable

      if params.require(:sketch_layer).key?(:strokes)
        layer.update!(strokes: raw_strokes)
        broadcast_conception_change!(recording.bucket_id,
                                     payload: { "user" => { "id" => Current.user.id } })
        return head :ok
      end

      layer.update!(name: params.require(:sketch_layer).require(:name))
      # Le titre du recording porte le calque partout ailleurs (recherche,
      # activité, corbeille) : le nom le suit.
      recording.update!(title: layer.display_label)
      broadcast_conception_change!(recording.bucket_id)
      redirect_to project_conception_editor_path(recording.bucket), status: :see_other,
                  notice: t("conceptio.editor.sketch.renamed", name: layer.name)
    rescue ActiveRecord::RecordInvalid
      respond_to do |format|
        format.json { head :unprocessable_content }
        format.html do
          redirect_to project_conception_editor_path(recording.bucket), status: :see_other,
                      alert: t("conceptio.editor.sketch.invalid")
        end
      end
    end

    def destroy
      recording = design_recording!("SketchLayer", params[:id])
      return unless ensure_editor!(recording.bucket_id)
      design = recording.bucket
      recording.trash!
      recording.record_event!(actor: Current.user, action: "trashed")
      broadcast_conception_change!(design.id)
      redirect_to project_conception_editor_path(design), status: :see_other,
                  notice: t("conceptio.editor.sketch.removed", name: recording.recordable.display_label)
    end

    private

    def default_name
      t("conceptio.editor.sketch.default_name", date: l(Date.current))
    end

    # Le calque déjà composé pour cet UUID client, s'il existe — recherché sur
    # la SPINE (`Recording`), qui est ce que le contrôleur manipule partout
    # ailleurs. Un calque en corbeille compte : le rejeu ne doit pas ressusciter
    # une suppression en recomposant un doublon.
    def replayed_layer(uid)
      layer = SketchLayer.find_by(client_uid: uid)
      layer && Recording.find_by(recordable: layer)
    end

    # Le corps JSON arrive en ActionController::Parameters imbriqués : on les
    # rend au modèle en Hash bruts — c'est SA validation qui fait la police.
    def raw_strokes
      Array(params.require(:sketch_layer)[:strokes]).map do |s|
        s.respond_to?(:to_unsafe_h) ? s.to_unsafe_h : s
      end
    end
  end
end
