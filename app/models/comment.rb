class Comment < ApplicationRecord
  include Recordable
  include HasVoiceNote # voice note (#32)
  has_rich_text :body

  # 1100 §4.4/§4.7 — un commentaire est interne (le défaut, tout fil de la
  # spine) ou une RÉPONSE sortante : partie par email à l'expéditeur d'origine
  # d'un forward, et affichée comme telle dans le fil. Le destinataire n'est
  # jamais stocké ici — il se dérive du forward parent (immuable), la spine
  # garantit qu'un reply n'existe que là (Recording#reply_comment_under_forward).
  # #818 — et une troisième nature : ENTRANTE. La réponse de l'expéditeur revient
  # par ActionMailbox (le Reply-To que nous posons est l'adresse d'entrée du
  # projet) et rejoint le fil du transfert au lieu d'ouvrir un élément de plus.
  # « Comments and replies stay attached to the forwarded email » — les trois
  # natures vivent donc sous le MÊME recording.
  KINDS = %w[internal reply inbound].freeze

  # Ce qu'un composer a le droit de produire. « inbound » n'est jamais écrit
  # depuis l'app : il naît du courrier reçu, et lui seul. Sans cette seconde
  # liste, le contrôleur — qui filtre sur `KINDS` — aurait laissé n'importe qui
  # forger un message « reçu du client ».
  COMPOSABLE_KINDS = %w[internal reply].freeze

  validates :kind, inclusion: { in: KINDS }

  # #818 — les pièces jointes d'une réponse entrante. Sans elles, threader un
  # email aurait fait PERDRE ses fichiers, là où le comportement d'avant (un
  # nouveau transfert) les gardait : threader ne doit rien coûter.
  has_many_attached :attachments

  def reply? = kind == "reply"
  def inbound? = kind == "inbound"

  # Qui a écrit, quand ça vient du dehors : l'adresse lue dans l'email. Elle ne
  # se dérive pas du transfert — un tiers en copie répond aussi.
  def author_label = from_email.presence || recording&.creator&.display_name

  # #819 — à QUI une réponse SORTANTE est partie. La vue du transfert lisait
  # cette adresse sur son `@inbox_forward` ; la ligne PARTAGÉE du fil
  # (`shared/_comment_line`) n'a pas de transfert sous la main, elle n'a que le
  # commentaire. On la lit donc là où la spine la garantit déjà : le parent d'un
  # « reply » est forcément un InboxForward avec un expéditeur connu
  # (Recording#reply_comment_under_forward).
  def reply_to_email
    forward = recording&.parent
    forward&.recordable_type == "InboxForward" ? forward.recordable&.from_email : nil
  end

  # #739 — QUI peut corriger un commentaire : son auteur, et lui seul. Même
  # règle que le chat et les pings (`CampfireLine#editable_by?`), écrite ici
  # pour que l'UI et le contrôleur lisent le MÊME prédicat — un item de menu ne
  # peut alors pas proposer un geste qui finirait en 403.
  #
  # Le porteur du droit est le RECORDING (c'est lui qui a un créateur), pas le
  # recordable : un commentaire ne connaît son auteur qu'à travers lui.
  def editable_by?(user) = user.present? && recording&.creator_id == user.id

  # #799 — ÉCART ASSUMÉ avec le chat, consigné plutôt qu'aligné.
  #
  # `CampfireLine#destroyable_by?` s'ouvre depuis #799 aux admins du hub ; ici
  # non. La raison n'est pas l'oubli : une ligne de chat est DÉTRUITE, sans
  # recours, et rien d'autre ne permettait de la retirer — c'est ce trou que #799
  # bouche. Un commentaire, lui, va à la CORBEILLE (`Recording#trash!`) : il est
  # récupérable, et le fil qui le porte est lui-même jetable par la spine. La
  # même urgence ne s'y présente donc pas dans les mêmes termes.
  #
  # Aligner est défendable — le cas « commentaire parti avec une donnée
  # sensible » existe aussi. Mais ça change une permission de la SPINE, donc de
  # tous les écrans qui portent un fil, et #799 se borne au chat. À décider
  # explicitement, pas à glisser dans une issue voisine.
  def trashable_by?(user) = editable_by?(user)
end
