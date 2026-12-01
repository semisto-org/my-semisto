module Conception
  # #1192 (ISC-1212/1215) — L'ÉCRITURE D'UNE PRÉFÉRENCE DE VUE DE L'ÉDITEUR.
  #
  # Un seul geste pour les trois familles de calques (WASPA, WalOnMap, croquis) :
  # le client envoie un DELTA, le modèle le nettoie et le fusionne
  # (`ConceptioLayerPreferences`). Aucune vérité de conception n'est touchée —
  # ce qui s'écrit ici, c'est ce que CETTE personne veut voir.
  #
  # ── LA GARDE, ET LE PIÈGE QU'ELLE ÉVITE ────────────────────────────────────
  #
  # `design_recording!` pose la SEULE question qui vaille ici : « ce design
  # existe-t-il pour toi ? ». Non → 404, comme partout (règle en tête de
  # `ConceptionEditorRole`) — un utilisateur d'un autre hub, ou un non-membre
  # sans grant, n'apprend rien de l'existence du chantier.
  #
  # **`ensure_editor!` n'est délibérément PAS appelé**, et c'est le piège de
  # l'issue. Le rôle Lecteur (ISC-503) borne l'écriture de CONCEPTION : tracer,
  # composer, caler. Masquer un calque pour soi n'est pas de la conception — le
  # lecteur qui relit un plan en réunion a le même besoin de fermer l'œil des
  # sols que le designer qui le dessine, et un `ensure_editor!` posé par réflexe
  # le lui refuserait en lui laissant un éditeur dont les yeux ne tiennent pas.
  # Un coordinateur (grant sans appartenance) est dans le même cas.
  #
  # Ce que cette porte n'ouvre pas, et qui la rend sûre : la préférence s'écrit
  # sur `Current.user`, JAMAIS sur un utilisateur passé en paramètre. A ne peut
  # pas changer la vue de B, même en forgeant la requête — il n'y a pas de
  # paramètre pour le dire (ISC-1215).
  class LayerPreferencesController < BaseController
    def update
      concept = design_recording!("Concept", params.require(:concept_id))
      ConceptioLayerPreferences.merge!(user: Current.user, design_id: concept.bucket_id, patch: delta)
      head :no_content
    end

    private

    # `to_unsafe_h` assumé : le filtrage ne se fait pas ici mais dans
    # `ConceptioLayerPreferences.sanitize`, à côté du catalogue qui décide des
    # clés admissibles — une liste blanche recopiée au contrôleur vieillirait.
    def delta
      raw = params[:preferences]
      raw.is_a?(ActionController::Parameters) ? raw.to_unsafe_h : {}
    end
  end
end
