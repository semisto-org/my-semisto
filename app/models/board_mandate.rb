# Gouvernance (audit comptable 2026-10-20, priorité 4) — UN MANDAT au conseil
# d'administration d'une structure : qui, quelle fonction, depuis quand,
# jusqu'à quand, nommé par quelle AG, publié au Moniteur belge quand.
#
# Le CSA demande que toute nomination et toute cessation de fonction d'un
# administrateur soit déposée au greffe pour publication aux annexes du
# Moniteur belge (le délai pratique : un mois). Les administrateurs d'une ASBL
# sont aussi ses bénéficiaires effectifs : chaque changement oblige à mettre à
# jour le registre UBO dans le mois (`Structure#ubo_status`).
#
# Le mandataire n'est pas forcément un membre enregistré ici (un administrateur
# peut ne pas être membre) : `member` est facultatif, `full_name` fait foi.
class BoardMandate < ApplicationRecord
  ROLES = %w[president vice_president tresorier secretaire administrateur delegue_gestion_journaliere].freeze
  # Une nomination non publiée depuis plus longtemps que ceci est en retard.
  PUBLICATION_DELAY = 30.days
  # Un mandat qui finit dans moins de ceci s'annonce (à renouveler en AG).
  RENEWAL_NOTICE = 90.days

  belongs_to :hub
  scope_regime :hub # ISC-204
  include BelongsToStructure
  belongs_to :member, optional: true
  belongs_to :appointed_by_assembly, class_name: "GeneralAssembly", optional: true

  normalizes :full_name, with: ->(name) { name.strip }

  validates :full_name, presence: true
  validates :role, inclusion: { in: ROLES }
  validates :starts_on, presence: true
  validate :dates_in_order
  validate :assembly_of_same_structure
  validate :member_of_hub

  before_validation -> { self.full_name = member.name if full_name.blank? && member }

  scope :ordered, -> { order(Arel.sql("array_position(ARRAY[#{ROLES.map { |r| connection.quote(r) }.join(", ")}]::varchar[], role)"), :full_name) }

  # En fonction à `on` : commencé, ni terminé (démission, révocation), ni arrivé à terme.
  scope :current, ->(on = Date.current) {
    where(starts_on: ..on).where("ended_on IS NULL OR ended_on > ?", on).where("ends_on IS NULL OR ends_on >= ?", on)
  }

  def current?(on = Date.current) = starts_on <= on && (ended_on.nil? || ended_on > on) && (ends_on.nil? || ends_on >= on)

  # Ce qui demande un geste, pour l'écran Gouvernance et l'accueil :
  #   :to_publish — en fonction, pas publié, nommé il y a plus d'un mois ;
  #   :expired    — arrivé à terme sans avoir été clôturé ni renouvelé ;
  #   :expiring   — arrive à terme dans les trois mois.
  def alerts(on = Date.current)
    return [] if ended_on && ended_on <= on
    list = []
    list << :to_publish if published_on.nil? && starts_on <= on - PUBLICATION_DELAY
    if ends_on && ends_on < on
      list << :expired
    elsif ends_on && ends_on <= on + RENEWAL_NOTICE
      list << :expiring
    end
    list
  end

  # Le dernier changement du conseil : une nomination ou une fin de mandat.
  def self.last_change_on(structure)
    where(structure: structure).pluck(:starts_on, :ended_on).flatten.compact.max
  end

  private

  def dates_in_order
    return unless starts_on
    errors.add(:ends_on, :board_mandate_before_start) if ends_on && ends_on < starts_on
    errors.add(:ended_on, :board_mandate_before_start) if ended_on && ended_on < starts_on
  end

  def assembly_of_same_structure
    return unless appointed_by_assembly
    errors.add(:appointed_by_assembly, :invalid) unless appointed_by_assembly.structure_id == structure_id
  end

  # ISC-204 — le membre lié est inscrit dans CE hub, comme ceux que le formulaire
  # propose : un `member_id` d'un autre hub glissé dans la requête (écran ou API)
  # ne passe pas, et son nom ne vient donc pas remplir `full_name`.
  def member_of_hub
    return unless member && member_id_changed?
    errors.add(:member, :invalid) unless member.member_enrollments.exists?(hub_id: hub_id)
  end
end
