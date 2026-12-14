class BoostsController < ApplicationController
  before_action :require_hub

  # ISC-188 — "Vous avez des 🚀 Boosts !" : every boost given to the current
  # user's recordings (and their chat/ping messages), grouped by date. Reached
  # via the Basecamp menu / Shift+O / the bottom-left profile menu.
  #
  # #1040 — DEUX niveaux de groupement, pas un : la journée, puis l'ÉLÉMENT
  # boosté. Trois personnes qui boostent le même message faisaient trois lignes
  # qui se répétaient ; elles font maintenant une carte et trois pastilles.
  # L'ordre — le plus récent d'abord, dans les journées comme dans les cartes —
  # tient tout seul : `MesBoosts.recus` trie déjà en `created_at: :desc`
  # et `group_by` conserve l'ordre de première apparition.
  def index
    return if redirige_ecran_du_hub_vers_react

    # Le calcul vit au modèle (`MesBoosts`), lu aussi par l'API de l'écran v2.
    @groups = MesBoosts.jours(Current.user, current_hub)
  end

  # ISC-183/184 — boost a recording with an emoji and/or short text. No length
  # cap (ISC-185). Default 🙌 when the user just taps the 🚀 button with no
  # explicit content.
  def create
    # #1170 (ISC-1072) — la résolution s'élargit, le REFUS se déplace au modèle.
    # Sans ça, booster un élément d'un projet qu'on lit répondrait 404 (« ça
    # n'existe pas ») alors qu'on vient de le lire à l'écran. `Boost` inclut
    # `ProjectWriteGuarded` : la réponse est un 403 franc.
    recording = openable_recordings.find(params[:recording_id])
    recording.boost!(booster: Current.user, content: boost_content)
    redirect_back fallback_location: root_path
  end

  # ISC-186 — remove your OWN boost only ("Remove" 🗑️). Forbidden on someone
  # else's; not found if it points outside the active hub.
  def destroy
    boost = Boost.where(boostable_type: "Recording").find(params[:id])
    return head :forbidden unless boost.removable_by?(Current.user)
    return head :not_found unless recording_in_hub?(boost.boostable_id)

    boost.destroy!
    redirect_back fallback_location: root_path
  end

  private

  # Boost = emoji et/ou texte court, plafonné à 16 caractères (décision Michael
  # 2026-06-30 ; cf. Boost::MAX_LENGTH). Tronqué ici pour qu'aucun chemin (UI ou
  # API) ne fasse échouer la validation.
  def boost_content
    (params[:content].to_s.strip.presence || "🙌")[0, Boost::MAX_LENGTH]
  end

  def recording_in_hub?(recording_id)
    visible_recordings.exists?(id: recording_id)
  end
end
