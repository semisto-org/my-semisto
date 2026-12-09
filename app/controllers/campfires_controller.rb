class CampfiresController < ApplicationController
  before_action :require_hub

  # 2026-12 (décision Michael, 2026-12-04) : la page du salon (`show`) et celle de
  # ses fichiers (`files`) sont RETIRÉES, la Messagerie les remplace ; leurs
  # adresses redirigent (cf. `config/routes.rb`). Restent ce qu'appelle encore la
  # Messagerie v1 (`/messaging`) : marquer lu et supprimer le canal.

  # ── #1262 (ISC-1320) — LA RE-POSE DU MARQUEUR, PAGE OUVERTE ET VISIBLE ───────
  #
  # Ouvrir le salon le marque lu (`show`), mais on le laisse ouvert : sans cette
  # porte, une conversation qu'on suit en direct sous les yeux repasserait en
  # « nouveau » au premier rechargement. Le contrôleur Stimulus ne l'appelle que
  # si `document.visibilityState === "visible"` — onglet en arrière-plan, rien
  # n'est marqué lu, c'est justement là que le non-lu doit s'accumuler.
  #
  # PATCH et non GET : un geste qui mute ne se met pas derrière un lien, et c'est
  # ce qui le met hors de portée du préchargement de Turbo (#872).
  def read
    @recording = salons_ouvrables.find(params[:id])
    marquer_lu(@recording.recordable)
    head :no_content
  end

  # Supprimer le canal (Michael, 2026-11-02). Le canal part à la corbeille du
  # projet : il quitte la Messagerie et le projet, ses messages restent, et il
  # se restaure depuis la corbeille. Créateur du canal ou admin du hub
  # (`salon_supprimable?`) ; tout autre, même membre du projet, prend un 403.
  def destroy
    @recording = salons_ouvrables.find(params[:id])
    return head :forbidden unless salon_supprimable?(@recording)

    @recording.trash!
    redirect_to messagerie_path, status: :see_other, notice: t("flash.chats.salon_trashed", name: @recording.title)
  end

  private

  # Un canal supprimé (à la corbeille) ne s'ouvre plus : 404, comme ailleurs.
  def salons_ouvrables = openable_recordings.of_tool("Campfire").where.not(recordings: { status: "trashed" })

  # #1262 (ISC-1320) — le marqueur, posé AU SERVEUR, jamais sur une requête
  # SPÉCULATIVE. Turbo 8 précharge au survol (#872) : sans cette garde, passer
  # le curseur sur un lien de salon marquerait lu tout ce qu'on n'a pas encore
  # regardé — exactement le défaut que Mohammad a rapporté sur les
  # notifications le 2026-08-24.
  #
  # La diffusion suit la pose (ISC-1324) : mes AUTRES onglets éteignent leur
  # pastille. `broadcast_count_to` est la porte unique de #1261 — pas un second
  # canal, pas un second rendu.
  def marquer_lu(campfire)
    return if Current.user.nil? || requete_speculative?

    CampfireRead.touch_read(user: Current.user, campfire: campfire)
    Notification.broadcast_count_to(Current.user, current_hub)
  end
end
