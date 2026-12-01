class ParticipantCategory < ApplicationRecord
  include Recordable

  validates :label, presence: true
  validates :price_cents, :deposit_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  # Prix & acompte en euros (l'UI saisit des euros ; on stocke des cents).
  def price_euros = price_cents.to_i / 100.0
  def deposit_euros = deposit_cents.to_i / 100.0

  def price_euros=(value)
    self.price_cents = euros_to_cents(value)
  end

  def deposit_euros=(value)
    self.deposit_cents = euros_to_cents(value)
  end

  # Les champs d'un tarif que l'écran et l'API laissent écrire.
  TARIFF_FIELDS = %i[label price_euros deposit_euros quota].freeze

  # Pose un tarif sous la ParticipantList `list` (la formation). Rend son Recording.
  # Partagé par l'écran (`ParticipantCategoriesController#create`) et l'API.
  def self.add_to!(list, creator:, attributes:)
    category = new
    category.assign_tariff(attributes)
    Recording.compose!(bucket: list.bucket, creator: creator, parent: list, recordable: category, title: category.label)
  end

  # ON N'ÉCRIT QUE CE QUI A ÉTÉ ENVOYÉ (#975) : la clé ABSENTE ne touche à rien,
  # la clé PRÉSENTE et vide est un effacement volontaire (prix/acompte → 0, quota →
  # illimité). Le tarif reste la source de vérité de la facturation du formulaire
  # public : corriger son libellé ne doit jamais effacer son acompte.
  def assign_tariff(attributes)
    attrs = attributes.to_h.symbolize_keys
    self.label = attrs[:label] if attrs.key?(:label)
    self.price_euros = attrs[:price_euros] if attrs.key?(:price_euros)
    self.deposit_euros = attrs[:deposit_euros] if attrs.key?(:deposit_euros)
    self.quota = attrs[:quota].presence if attrs.key?(:quota)
  end

  # Corrige un tarif existant ; le titre du recording suit le libellé (recherche,
  # activité, corbeille le lisent là).
  def update_tariff!(attributes)
    assign_tariff(attributes)
    save!
    recording.update!(title: label)
    self
  end

  # 2026-11-04 — SUPPRIMER UN AUTRE TARIF. Le tarif part à la corbeille du
  # projet (restaurable), jamais en dur. On refuse tant qu'il porte de
  # l'histoire : une inscription (même annulée, elle garde son dû calculé sur ce
  # prix) ou un pack actif qui le contient. Le prix de base (premier tarif de la
  # liste) ne se supprime pas : c'est lui que facture le formulaire public.
  def registrations_count
    Participant.where(participant_category_id: id)
               .where(id: Recording.where(recordable_type: "Participant").where.not(status: "trashed").select(:recordable_id))
               .count
  end

  def packs_count
    TrainingPackItem.where(participant_category_id: id)
                    .where(training_pack_id: Recording.active.where(recordable_type: "TrainingPack").select(:recordable_id))
                    .count
  end

  def base_tariff?
    list = recording&.parent&.recordable
    list.respond_to?(:base_category) && list.base_category&.id == id
  end

  # Raison du refus (clé i18n + compte), ou nil si le tarif peut partir.
  def removal_blocker
    return [ :base, 0 ] if base_tariff?
    if (n = registrations_count).positive? then return [ :registrations, n ] end
    if (n = packs_count).positive? then return [ :packs, n ] end
    nil
  end

  def removable? = removal_blocker.nil?

  # #704 — une place est prise par une inscription VIVANTE. Deux conditions, pas
  # une : le statut métier (`cancelled` libère) ET le statut de spine (la
  # corbeille libère aussi). Ne compter que le premier faisait tenir une place à
  # un participant mis à la corbeille — nettoyer un doublon ne rouvrait alors
  # pas la place, et l'activité s'annonçait complète à tort.
  def inscriptions_vivantes
    Participant.where(participant_category_id: id)
               .where.not(status: "cancelled")
               .where(id: Recording.active.where(recordable_type: "Participant").select(:recordable_id))
               .preload(:payments, :registration_packs)
  end

  # #1077 — …et elle n'est prise QUE quand l'acompte est reçu. Une inscription
  # abandonnée sur la page Stripe tenait sa place indéfiniment ; elle compte
  # désormais parmi les `spots_pending`, et rend la place au bout de 24 h.
  def spots_taken = inscriptions_vivantes.count(&:seat_taken?)

  # Les réservations COURTES : quelqu'un est peut-être en train de payer. On ne
  # lui reprend pas sa place sous les doigts, mais on ne la lui garde pas six
  # semaines non plus.
  def spots_pending(now = Time.current) = inscriptions_vivantes.count { |pa| pa.seat_held?(now) }

  # Capacité (quota nullable = illimité) — pour l'inscription publique. Elle compte
  # les places prises PLUS les réservations en cours : c'est ce qui empêche à la fois
  # de survendre et de refuser une place à quelqu'un qui paie pendant qu'un autre a
  # abandonné.
  def occupied_spots(now = Time.current)
    inscriptions_vivantes.count { |pa| pa.seat_taken? || pa.seat_held?(now) }
  end

  def spots_left = quota.present? ? [ quota - occupied_spots, 0 ].max : nil
  def full? = quota.present? && occupied_spots >= quota

  private

  def euros_to_cents(value)
    return 0 if value.blank?
    (value.to_s.tr(",", ".").to_d * 100).round
  end
end
