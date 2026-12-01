class CampfiresController < ApplicationController
  before_action :require_hub

  # #1204 — LE DERNIER ÉCRAN D'OUTIL RESTÉ FERMÉ. #1170 a fait passer le point de
  # passage unique des écrans de détail (`visible_recording!`) de
  # `visible_recordings` à `openable_recordings` ; le Chat ne l'emprunte pas — il
  # résout son salon lui-même, pour borner le type — et il était donc resté sur
  # l'ancienne porte. Mesuré : un membre du hub non membre du projet prenait un
  # 404 sur `/campfires/:id` quand tous les autres outils du même projet
  # s'ouvraient. Ce n'est pas une doctrine d'accès qu'on change ici, c'est celle
  # de #1170 qu'on finit d'appliquer : l'écriture reste refusée par
  # `ProjectWriteGuarded` (`CampfireLine`), et le composer ne se rend plus.
  def show
    # Scoper au type Campfire : un id de recording d'un autre outil (ex. Message Board)
    # doit donner un 404 propre, pas un 500 (`recordable.lines` n'existe que sur Campfire).
    @recording = salons_ouvrables.find(params[:id])
    @lines = @recording.recordable.lines.dans_le_flux.includes(*CampfireLine::AVEC_LE_FIL, link_preview: { image_attachment: :blob }).order(:created_at).last(100)
    # #796 — la ligne à laquelle le composer répond, cherchée dans CE salon.
    @reply_to = @recording.recordable.lines.find_by(id: params[:reply_to])
    marquer_lu(@recording.recordable)
  end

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

  # « Voir tous les fichiers publiés ici » — leur entrée de ··· du chat. Un
  # fichier posté dans une conversation se perd dès qu'elle défile ; c'est
  # justement pour ça qu'ils lui donnent une page.
  def files
    @recording = salons_ouvrables.find(params[:id])
    @lines = @recording.recordable.lines
                       .joins(attachment_attachment: :blob)
                       .includes(:creator)
                       .order(created_at: :desc)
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
