# Phase 6b.2 — un « pack d'inscription » : lot de tarifs (ParticipantCategory) d'UNE
# activité de formation, vendu ensemble à prix groupé, que le participant sélectionne
# à son inscription (il peut en prendre plusieurs). Fidèle au legacy
# `academy/training_pack` (rattaché à une formation, groupe des catégories, LE PRIX
# VIT SUR LE PACK).
#
# RECORDABLE, comme ParticipantCategory (invariant « tout est un Recording — pas
# d'architecture parallèle pour les outils métier »). Le pack est composé sous la
# `ParticipantList` de l'activité, sur le bucket de l'activité (Project kind:academy) :
# il hérite spine, corbeille, activité et API par construction (exposé via /recordings).
# Son scope (hub + activité) vient de son Recording — pas de colonne hub_id/project_id.
class TrainingPack < ApplicationRecord
  include Recordable

  # Composition : les tarifs regroupés par ce pack (+ quantité par tarif).
  has_many :training_pack_items, dependent: :destroy
  has_many :participant_categories, through: :training_pack_items

  # Sélections par des participants (recettes). On REFUSE la suppression d'un pack
  # déjà sélectionné, pour préserver l'historique de recettes (le reporting en dépend).
  has_many :registration_packs, dependent: :restrict_with_error

  validates :name, presence: true
  validates :price_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  # L'activité (bucket) sur laquelle vit le pack, via son Recording.
  def activity = recording&.bucket

  # Les champs d'un pack que l'écran et l'API laissent écrire.
  EDITABLE_FIELDS = %i[name price_euros deposit_euros].freeze

  # Pose un pack sous la ParticipantList `list` (la formation). Rend son Recording.
  # Partagé par l'écran (`ParticipantLists::TrainingPacksController`) et l'API.
  def self.add_to!(list, creator:, attributes:)
    attrs = attributes.to_h.symbolize_keys
    Recording.compose!(
      bucket: list.bucket, creator: creator, parent: list,
      recordable: new(name: attrs[:name], price_euros: attrs[:price_euros], deposit_euros: attrs[:deposit_euros]),
      title: attrs[:name]
    )
  end

  # #975 — ON N'ÉCRIT QUE CE QUI A ÉTÉ ENVOYÉ. Un `PATCH` qui ne portait pas
  # `deposit_euros` posait quand même `deposit_euros = nil`, que le setter traduit
  # par ZÉRO : corriger le nom d'un pack effaçait son acompte, et le formulaire
  # public débitait ensuite l'inscrit du montant total. La clé PRÉSENTE et vide
  # reste un effacement volontaire (→ 0) ; la clé ABSENTE ne touche à rien.
  # `items` (facultatif) réconcilie la composition du pack (cf. `sync_items!`).
  def update_from!(attributes, items: nil)
    attrs = attributes.to_h.symbolize_keys
    transaction do
      self.name = attrs[:name] if attrs.key?(:name)
      self.price_euros = attrs[:price_euros] if attrs.key?(:price_euros)
      self.deposit_euros = attrs[:deposit_euros] if attrs.key?(:deposit_euros)
      save!
      recording.update!(title: name)
      sync_items!(items)
    end
    self
  end

  # Réconcilie la composition du pack (pack↔tarifs) depuis `items` =
  # { category_id => quantité }. Quantité 0/vide → tarif retiré ; > 0 →
  # ajouté/mis à jour. `items` vide → rien ne bouge.
  def sync_items!(items)
    return if items.blank?

    items.each do |category_id, qty|
      quantity = qty.to_i
      item = training_pack_items.find_by(participant_category_id: category_id)
      if quantity <= 0
        item&.destroy
      elsif item
        item.update!(quantity: quantity)
      else
        training_pack_items.create!(participant_category_id: category_id, quantity: quantity)
      end
    end
  end

  # Prix en euros — lecture (affichage) et écriture (formulaire, qui saisit des euros ;
  # on stocke des cents, comme ParticipantCategory).
  def price_euros = price_cents.to_i / 100.0

  def price_euros=(value)
    self.price_cents = value.blank? ? 0 : (value.to_s.tr(",", ".").to_d * 100).round
  end

  # Acompte du pack (comme ParticipantCategory) — euros ↔ cents.
  def deposit_euros = deposit_cents.to_i / 100.0

  def deposit_euros=(value)
    self.deposit_cents = value.blank? ? 0 : (value.to_s.tr(",", ".").to_d * 100).round
  end

  # Somme des prix individuels des tarifs regroupés (× quantité) — sert à afficher
  # l'économie réalisée par le pack (prix groupé vs somme des tarifs).
  def individual_total_cents
    training_pack_items.includes(:participant_category).sum { |i| i.participant_category.price_cents.to_i * i.quantity }
  end

  def savings_cents = individual_total_cents - price_cents

  # Réduction du pack vs somme des tarifs individuels, en % entier (ex. Duo à 1700 €
  # pour 2 × 980 € → 13). nil si le pack n'est pas moins cher (rien à afficher).
  def savings_percent
    total = individual_total_cents
    return nil unless total.positive? && savings_cents.positive?
    (savings_cents * 100.0 / total).round
  end

  # Nombre de personnes couvertes par le pack (Σ quantités des tarifs regroupés).
  # Un pack sans composition couvre 1 personne. Le formulaire public demande le nom
  # des (seats - 1) accompagnant·e·s.
  def seats
    [ training_pack_items.sum(:quantity), 1 ].max
  end

  # Les tarifs du pack « dépliés » par quantité ([cat, cat] pour un Duo) — sert à
  # attribuer une catégorie à chaque participant créé (capacité comptée par personne).
  def expanded_categories
    training_pack_items.includes(:participant_category).flat_map { |i| [ i.participant_category ] * i.quantity }
  end

  # #1076 — LES SÉLECTIONS QUI COMPTENT. Une inscription en doublon, mise à la
  # corbeille ou annulée, gardait sa `registration_pack` : le bloc « Packs
  # d'inscription » affichait « 2 sélections · 3 400 € » avec la même personne deux
  # fois, alors qu'un seul duo a été vendu. On lit donc les sélections à travers le
  # recording du participant — actif — et son statut — non annulé —, exactement le
  # filtre que `ExpectedRevenue` applique déjà aux montants.
  def active_registration_packs
    registration_packs.joins(participant: :recording)
                      .where(recordings: { status: "active" })
                      .where.not(participants: { status: "cancelled" })
  end

  # Recette totale déjà engagée sur ce pack (Σ des sous-totaux figés des sélections).
  def revenue_cents = active_registration_packs.sum(Arel.sql("registration_packs.price_cents * registration_packs.quantity"))

  def sales_count = active_registration_packs.count
end
