class Boost < ApplicationRecord
  # ISC-1072 (#1170) — « aucune action qui crée des données sur le projet », dit
  # Michael, et le boost est le premier nommé. Refusé au modèle, donc aussi par
  # l'API et la console, pas seulement par le bouton qu'on ne rend plus.
  include ProjectWriteGuarded

  # Spine annexe (ISC-9 / ISC-190): a Boost is a polymorphic annotation of a
  # Recording (any recordable: message, comment, to-do, card, check-in,
  # document…) OR an off-spine chat/ping message (Campfire line, PingMessage —
  # ISC-69). One write, inherited everywhere; no parallel architecture.
  belongs_to :boostable, polymorphic: true
  belongs_to :booster, class_name: "User"

  # ISC-183 — a boost is an emoji and/or a short text. We require *some* content,
  # capped at 16 characters (Michael's decision 2026-06-30, overriding the
  # earlier ISC-185 "no limit"): written boosts are tiny by design ("16 chars
  # max", matching the Claude Design mockup). The cap covers emoji boosts too
  # (always well under 16). Enforced here AND truncated controller-side.
  MAX_LENGTH = 16
  validates :content, presence: true, length: { maximum: MAX_LENGTH }

  # ISC-184 — la bande de quick-emoji du composeur. Vocabulaire posé ICI et pas
  # dans une vue : le composeur est rendu par plusieurs écrans (barre partagée,
  # fiche to-do) et la bande doit être la même partout. Au-delà de ces dix, le
  # champ de texte accepte n'importe quel emoji — sélecteur de l'app ou du système.
  QUICK = %w[🙌 👍 👏 👋 ❤️ 😂 😊 🎉 💪 🔥].freeze

  # #596 — la grille de réaction en tête du menu ··· d'une ligne de chat. Chez
  # eux, cette grille fait **8 emoji sur 2 rangées de 4** (relevé du 2026-08-03).
  # Le jeu n'est pas réinventé pour l'occasion : il se DÉRIVE de `QUICK`, qui est
  # déjà le vocabulaire des quick-emoji du composeur. La grille et la bande
  # partagent donc leur tête, et ne peuvent pas diverger en silence — c'est toute
  # la raison pour laquelle `QUICK` vit au modèle et pas dans une vue.
  #
  # Écart assumé avec leur capture : leur huitième est 🚀, le nôtre 🎉, parce que
  # notre 🙌 (le boost par défaut de l'app, `CampfireLinesController#boost`) prend
  # la première case. Sept des huit sont communs.
  QUICK_MENU = QUICK.first(8).freeze

  scope :chronological, -> { order(:created_at) }

  # v2 : une réaction posée ou retirée sur un message direct se voit en direct.
  # La v1 ne rediffusait pas ce cas (elle le fait pour une ligne de canal, par
  # `CampfireLine#boost!`, qui envoie déjà son signal) ; le signal JSON suffit,
  # la v1 n'est pas touchée.
  after_commit :signaler_la_messagerie, on: %i[create destroy], if: -> { boostable_type == "PingMessage" }

  def signaler_la_messagerie
    Messagerie::Diffusion.message!(boostable, :modifie) if boostable
  end

  # ISC-186 — you can only remove your OWN boost ("Remove" 🗑️), never someone
  # else's.
  def removable_by?(user) = booster_id == user&.id

  # Le projet du boosté. Une ligne de chat ou un message de ping vit hors spine :
  # `bucket` n'y répond pas, la garde se tait et le comportement d'avant tient.
  def projet_garde_ecriture
    boostable.respond_to?(:bucket) ? boostable.bucket : nil
  end
end
