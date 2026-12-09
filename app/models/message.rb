class Message < ApplicationRecord
  include Recordable
  include PiecesRichesSures # corps riche : pièces triées à l'écriture, v1 comprise
  include BodyMentions # #786 — citer quelqu'un dans le corps le prévient, abonné ou non
  include HasVoiceNote # voice note (#32)
  has_rich_text :body

  # La catégorie est un référentiel de projet (MessageCategory) depuis le
  # 2026-08-01. La colonne `category` reste remplie en miroir : rien ne se perd,
  # et une lecture qui l'utilisait encore continue de marcher.
  belongs_to :message_category, optional: true

  # « Nouvelles du mois » est réservée aux admins du hub (2026-11-02) : l'écran
  # ne la propose pas aux autres, et le modèle refuse si on la force (API, POST
  # direct). Voir `MySemisto::NouvellesDuMois.reservee_pour?`.
  class CategoryReserved < StandardError; end

  def self.guard_category!(category, user)
    raise CategoryReserved if MySemisto::NouvellesDuMois.reservee_pour?(category, user)
  end

  # Écrire la catégorie par son objet tient les deux à jour d'un coup.
  def categorize!(category)
    update!(message_category: category, category: category&.name)
  end

  # Le libellé à afficher — avec son emoji quand le référentiel en porte un.
  def category_label = message_category&.label.presence || category.presence

  # ISC-14 — le PIN (relevé 02-messageboard §Pinned) : ≤10 par board, enforce
  # AU MODÈLE comme le relevé l'exige — l'UI peut mentir, pas la validation.
  # `pinned_at` sert aussi d'ordre d'affichage dans la section épinglée.
  PIN_CAP = 10

  validate :pin_cap_per_board, if: -> { pinned_at_changed? && pinned_at? && recording&.parent_id }

  def pinned? = pinned_at.present?

  # #793 — QUI peut corriger un message APRÈS publication : son créateur, ou un
  # admin du hub. C'est le relevé (02-messageboard §« Edit a message » : *Only
  # the creator, admins, or owners can edit after posting*) ; chez nous
  # n'importe quel membre du projet pouvait réécrire le message d'un autre, et
  # aucun écart assumé n'était écrit nulle part.
  #
  # La règle vit sur le MODÈLE, comme `Comment#editable_by?` : l'écran, le
  # contrôleur web et l'API polymorphe lisent alors le MÊME prédicat. Une règle
  # posée dans la vue est une règle que l'API contourne — ce projet l'a déjà
  # payé deux fois (#731, #771).
  #
  # Le porteur du droit est le RECORDING (c'est lui qui a un créateur), pas le
  # recordable : un message ne connaît son auteur qu'à travers lui.
  #
  # L'ÉPINGLAGE, lui, reste ouvert à tout membre : le relevé ne lui met aucune
  # garde (§« Pin a message » ne parle que du plafond de dix). Épingler est un
  # geste d'équipe — dire « ceci compte » n'est pas réécrire ce que l'autre a dit.
  def editable_by?(user)
    return false if user.blank?
    return true if recording&.creator_id == user.id

    hub = recording&.bucket&.hub
    return false if hub.blank?

    hub.memberships.find_by(user: user)&.admin? || false
  end

  # ── Parité interface ↔ API (2026-10-05) ─────────────────────────────────────
  #
  # Publier, corriger et épingler vivaient dans `MessagesController` : l'API
  # polymorphe composait un message sans catégorie, sans références et sans
  # prévenir personne. Les gestes descendent ici ; l'écran et le jeton les
  # appellent tous les deux.

  # #785 — publier : composer, catégoriser (par l'objet, miroir compris), le
  # corps, les références, l'abonnement de l'auteur, la trace, puis « qui est
  # prévenu ». Le bloc sert à l'écran pour la note vocale, AVANT la
  # synchronisation des références — l'ordre d'avant.
  def self.post!(board, creator:, title:, body:, category_id: nil, notify: nil, notify_user_ids: nil)
    category = MessageCategory.where(bucket: board.bucket, id: category_id).first
    guard_category!(category, creator)
    recording = Recording.compose!(bucket: board.bucket, creator: creator, parent: board,
                                   recordable: new, title: title)
    recording.recordable.categorize!(category)
    recording.recordable.update!(body: body)
    yield recording if block_given?
    recording.sync_references!
    recording.subscribe!(creator)
    recording.record_event!(actor: creator, action: "created")
    PostNotification.call(recording, actor: creator, kind: "message", mode: notify, user_ids: notify_user_ids)
    MySemisto::NouvellesDuMois.envoyer!(recording) # une nouvelle du mois part aux membres
    recording
  end

  # Corriger un message publié. Seules les clés PRÉSENTES bougent (un titre vide
  # est ignoré) ; la garde `editable_by?` reste à l'appelant, qui doit dire son
  # refus dans sa langue (redirection ou 403). Le bloc sert à la note vocale.
  def revise!(actor:, attrs:)
    attrs = attrs.to_h.with_indifferent_access
    if attrs.key?(:message_category_id)
      nouvelle = MessageCategory.where(bucket: recording.bucket, id: attrs[:message_category_id]).first
      # Garder la catégorie qu'il a déjà n'est pas la poser : un auteur qui
      # corrige une coquille n'a pas à être admin pour autant.
      Message.guard_category!(nouvelle, actor) unless nouvelle&.id == message_category_id
    end
    recording.update!(title: attrs[:title]) if attrs[:title].present?
    update!(body: attrs[:body]) if attrs.key?(:body)
    if attrs.key?(:message_category_id)
      categorize!(MessageCategory.where(bucket: recording.bucket, id: attrs[:message_category_id]).first)
    end
    yield if block_given?
    recording.sync_references!
    recording.record_event!(actor: actor, action: "updated")
    # Un message rangé APRÈS coup dans « Nouvelles du mois » part aussi — une
    # seule fois : corriger une nouvelle déjà envoyée ne réécrit à personne.
    MySemisto::NouvellesDuMois.envoyer!(recording)
    recording
  end

  # ISC-14 — épingler (le plafond de dix est une validation : `RecordInvalid`)
  # et désépingler. Seul l'épinglage laisse une trace, comme à l'écran.
  def pin!(actor:)
    update!(pinned_at: Time.current)
    recording.record_event!(actor: actor, action: "pinned")
  end

  def unpin! = update!(pinned_at: nil)

  private

  def pin_cap_per_board
    deja = Message.where.not(id: id).where.not(pinned_at: nil)
                  .joins(:recording).where(recordings: { parent_id: recording.parent_id })
                  .count
    errors.add(:pinned_at, "≤ #{PIN_CAP} messages épinglés par tableau") if deja >= PIN_CAP
  end
end
