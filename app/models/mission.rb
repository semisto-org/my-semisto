# 2026-11-03 — UNE MISSION DES FOOD FOREST HEROES (Michael, Welcome Day du
# 8 novembre). Un appel à bénévoles du hub : coordonner Semisto Experience aux
# Jardins d'ici, tenir la grainothèque, animer un chantier.
#
# LA DURÉE : `one_off` (ponctuelle, des dates) ou `role` (au long cours, sans
# fin prévue). L'ENVELOPPE D'HEURES (`hours_envelope`) est par mois pour un
# rôle, au total pour une mission ponctuelle ; elle se partage entre les Heroes
# assignés (étape 2).
#
# LES STATUTS :
#   proposed  — idée proposée par un membre, en attente d'un admin (étape 5) ;
#   open      — à pourvoir : les membres disent « Ça m'intéresse » ;
#   filled    — pourvue : l'équipe est au complet, la mission vit ;
#   completed — accomplie ;
#   archived  — retirée (lisible par les admins seuls).
#
# VISIBILITÉ : seulement dans le hub qui la publie. Seuls ses admins la créent
# et la corrigent.
class Mission < ApplicationRecord
  include AccentInsensitive

  # Les 9 chantiers du formulaire de positionnement (Tally Y5zkGq).
  CATEGORIES = %w[communication experience implementation academy_logistics kids
                  nursery_school plant_database conferences transversal].freeze
  STATUSES = %w[proposed open filled completed archived].freeze
  PUBLIC_STATUSES = %w[open filled completed].freeze
  # Étape 5 — ce que lisent les membres : les missions publiques et les idées
  # proposées (pour les soutenir d'un « +1 »).
  MEMBER_STATUSES = (PUBLIC_STATUSES + %w[proposed]).freeze
  PROPOSAL_ATTRIBUTES = %i[title description category duration_kind].freeze
  DURATION_KINDS = %w[one_off role].freeze
  LOCATION_KINDS = %w[on_site remote].freeze
  MAX_PHOTOS = 12
  EDITABLE_ATTRIBUTES = %i[title description status duration_kind starts_on ends_on places hours_envelope
                           category location_kind location first_step referent_id].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :referent, class_name: "Member", optional: true
  belongs_to :created_by, class_name: "Member", optional: true
  # Qui a agrandi l'enveloppe en dernier, et ce qu'elle valait avant (revue de
  # sécurité de #206). Personne ne relit ses propres heures : l'enveloppe qu'une
  # personne agrandit ne couvre pas SES heures, mesurées contre l'enveloppe
  # d'avant (`envelope_for`). Un agrandissement par quelqu'un d'autre vaut pour
  # tous, y compris le précédent : c'est une autre personne qui décide.
  belongs_to :envelope_raised_by, class_name: "User", optional: true
  # Étape 2 — le projet où les Heroes pointent leurs heures (« Semos »).
  belongs_to :project, optional: true

  has_many :photos, -> { order(:position, :id) }, class_name: "MissionPhoto", dependent: :destroy, inverse_of: :mission, autosave: true
  has_many :outcomes, -> { order(:position, :id) }, class_name: "MissionOutcome", dependent: :destroy, inverse_of: :mission, autosave: true
  has_many :indicators, -> { order(:position, :id) }, class_name: "MissionIndicator", dependent: :destroy, inverse_of: :mission, autosave: true
  has_many :interests, -> { order(:created_at, :id) }, class_name: "MissionInterest", dependent: :destroy, inverse_of: :mission
  has_many :assignments, -> { order(:created_at, :id) }, class_name: "MissionAssignment", dependent: :destroy, inverse_of: :mission
  has_many :votes, class_name: "MissionVote", dependent: :destroy, inverse_of: :mission
  has_many :thanks, -> { order(created_at: :desc, id: :desc) }, class_name: "MissionThank", dependent: :destroy
  # Étape 4 — les nouvelles de la mission, du plus récent au plus ancien.
  has_many :updates, -> { order(created_at: :desc, id: :desc) }, class_name: "MissionUpdate", dependent: :destroy, inverse_of: :mission

  has_rich_text :description
  # Étape 7 — l'écusson de la mission, généré par Magnific (`MissionCrest`).
  has_one_attached :crest

  normalizes :title, with: ->(v) { v.to_s.squish }
  normalizes :location, :category, with: ->(v) { v.to_s.squish.presence }

  validates :title, presence: true, length: { maximum: 120 }
  validates :status, inclusion: { in: STATUSES }
  validates :duration_kind, inclusion: { in: DURATION_KINDS }
  validates :location_kind, inclusion: { in: LOCATION_KINDS }
  validates :category, inclusion: { in: CATEGORIES }, allow_nil: true
  validates :places, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 50 }
  validates :hours_envelope, numericality: { greater_than: 0, less_than: 10_000 }, allow_nil: true
  validates :location, length: { maximum: 120 }
  validates :decision_note, length: { maximum: 2000 }
  validate :dates_in_order
  validate :referent_of_the_hub
  validate :project_of_the_hub

  # 2026-12-01 (Michael) — « Par défaut, le référent doit être moi sur toutes
  # les missions. » Une mission sans référent n'avait personne à prévenir : les
  # « Ça m'intéresse » de Cécile se perdaient. Le hub nomme un RÉFÉRENT PAR
  # DÉFAUT (réglage `missions_default_referent_id`) ; toute mission publiée
  # sans référent le reçoit. Une idée encore proposée n'en reçoit pas : elle le
  # prend quand un admin la valide.
  before_validation :apply_default_referent

  before_save :remember_envelope_raise, if: :hours_envelope_changed?
  before_save { self.published_at ||= Time.current if PUBLIC_STATUSES.include?(status) }
  before_save { self.completed_at = (completed? ? (completed_at || Time.current) : nil) }
  # Étape 9 — une mission qui s'ouvre s'annonce aux membres de ses chantiers.
  after_commit -> { MissionAlertJob.perform_later(id) }, on: %i[create update],
               if: -> { open? && alerted_at.nil? && saved_change_to_status? }

  scope :publicly_visible, -> { where(status: PUBLIC_STATUSES) }
  scope :in_category, ->(category) { CATEGORIES.include?(category.to_s) ? where(category: category) : all }
  # Les premiers pas d'abord, puis les plus récentes.
  scope :for_listing, -> { order(first_step: :desc, published_at: :desc, id: :desc) }

  SEARCH_FIELDS = [
    "missions.title", "COALESCE(missions.location, '')",
    "COALESCE((SELECT regexp_replace(rt.body, '<[^>]*>', ' ', 'g') FROM action_text_rich_texts rt " \
    "WHERE rt.record_type = 'Mission' AND rt.record_id = missions.id AND rt.name = 'description'), '')"
  ].freeze
  scope :matching, ->(query) {
    query.to_s.split.uniq.first(8).reduce(all) { |scope, word| scope.where(*ilike_unaccent(SEARCH_FIELDS, word)) }
  }

  # Les hubs dont ce membre lit les missions : ceux où il adhère, et ceux qu'il
  # administre (un admin prépare les missions de son hub).
  def self.hub_ids_for(member)
    return [] unless member
    ids = (MarketplaceListing.hubs_for(member).pluck(:id) + CarnetTeamMember.admin_hub_ids(member)).uniq
    # Le hub produit « Terranova » (Terranova Builder) n'est pas un hub de
    # terrain : on n'y publie pas de missions, on n'y vote pas de Hero du mois.
    Hub.where(id: ids).where.not(slug: Hub::PRODUCT_SLUG).pluck(:id)
  end

  DEFAULT_REFERENT_KEY = "missions_default_referent_id".freeze

  # Le référent par défaut des missions d'un hub, ou nil.
  def self.default_referent_for(hub)
    id = hub&.settings.is_a?(Hash) ? hub.settings[DEFAULT_REFERENT_KEY] : nil
    id.present? ? Member.find_by(id: id) : nil
  end

  def self.default_referent_id_for(hub) = default_referent_for(hub)&.id

  # Nommer (ou retirer, avec nil) le référent par défaut d'un hub.
  def self.set_default_referent!(hub, member)
    hub.update!(settings: (hub.settings || {}).merge(DEFAULT_REFERENT_KEY => member&.id))
  end

  STATUSES.each { |s| define_method(:"#{s}?") { status == s } }
  def role? = duration_kind == "role"
  def one_off? = duration_kind == "one_off"
  def remote? = location_kind == "remote"
  def publicly_visible? = PUBLIC_STATUSES.include?(status)
  def member_visible? = MEMBER_STATUSES.include?(status)
  def voted_by?(member) = member.present? && votes.any? { _1.member_id == member.id }
  # Une idée de membre (étape 5) : proposée, puis validée ou classée.
  def proposal? = proposed_at.present?

  def interest_of(member) = member && interests.detect { |i| i.member_id == member.id }
  def assignment_of(member) = member && assignments.detect { |a| a.member_id == member.id && a.live? }
  def hero?(member) = assignment_of(member)&.active? || false
  def referent?(member) = member.present? && referent_id == member.id

  # Les places prises : les Heroes et ceux qui ont été appelés.
  def taken_places = assignments.count(&:live?)
  def free_places = [ places - taken_places, 0 ].max

  # L'enveloppe d'heures de la période d'une ligne : le mois pour un rôle,
  # toute la mission pour une mission ponctuelle.
  # L'enveloppe qui s'applique aux heures de `user_id` : pour la personne qui
  # l'a agrandie, celle d'avant (ou l'actuelle si elle est plus petite).
  # nil : pas d'enveloppe, rien n'est retenu.
  def envelope_for(user_id)
    return hours_envelope unless envelope_before_raise && user_id && user_id == envelope_raised_by_id
    hours_envelope ? [ hours_envelope, envelope_before_raise ].min : envelope_before_raise
  end

  # Qui agit vraiment (revue de sécurité de #206) : le superadmin derrière une
  # prise d'identité passe avant l'identité empruntée.
  def self.envelope_actor = Current.impersonation&.superadmin || Current.user || Current.member&.user

  def envelope_period_for(date)
    role? ? date.beginning_of_month..date.end_of_month : nil
  end

  # « Qui a semé » : les heures données sur le projet de la mission.
  def contributions = MissionContributions.new(self)

  # Étape 4 — qui écrit les nouvelles : les Heroes, le référent, les admins.
  def can_post_update?(member, admin: false)
    return false unless member
    admin || referent?(member) || hero?(member)
  end

  def updated_this_month?(on = Date.current) = updates.of_month(on).exists?

  # « Mission accomplie » : un admin la déclare. Les Heroes gardent leur
  # histoire (`end_kind` « completed ») et reçoivent un merci.
  def complete!(by:)
    heroes = []
    transaction do
      assignments.select(&:live?).each do |a|
        heroes << a if a.active?
        a.end!(kind: "completed", by: by)
      end
      update!(status: "completed")
    end
    heroes
  end

  # Les photos, les résultats attendus et les indicateurs arrivent du
  # formulaire en lignes (`rows`) : une ligne avec `id` corrige l'existant, une
  # ligne sans `id` crée, et ce qui n'est plus envoyé disparaît. L'ordre des
  # lignes est l'ordre d'affichage.
  def assign_rows(outcomes: nil, indicators: nil, photos: nil)
    sync_rows(self.outcomes, outcomes, %i[title]) if outcomes
    sync_rows(self.indicators, indicators, %i[name unit target value]) if indicators
    sync_photo_rows(photos) if photos
  end

  private

  # L'agrandissement est signé par qui agit VRAIMENT : pendant une prise
  # d'identité, le superadmin derrière elle ; sinon la session de l'app (API
  # v2, écran) ou celle du portail (le référent depuis la mission). Retirer
  # l'enveloppe (nil) est un agrandissement à l'infini. Le même qui agrandit
  # encore garde l'enveloppe d'avant son PREMIER agrandissement ; revenir à
  # elle ou en dessous efface la trace. Un agrandissement par quelqu'un
  # d'autre reprend la trace à son nom.
  def remember_envelope_raise
    before, after = hours_envelope_change_to_be_saved
    if after && envelope_before_raise && after <= envelope_before_raise
      self.envelope_raised_by_id = nil
      self.envelope_before_raise = nil
      return
    end
    return if before.nil? # depuis « pas d'enveloppe » : ce n'est pas un agrandissement
    return unless after.nil? || after > before

    actor = self.class.envelope_actor
    return if actor && actor.id == envelope_raised_by_id
    self.envelope_raised_by_id = actor&.id
    self.envelope_before_raise = actor ? before : nil
  end

  def apply_default_referent
    return if referent_id.present? || proposed? || hub.nil?
    self.referent = self.class.default_referent_for(hub)
  end

  def sync_rows(association, rows, fields)
    rows = normalize_rows(rows)
    kept_ids = rows.filter_map { |r| r["id"].presence&.to_i }
    association.each { |record| record.mark_for_destruction unless kept_ids.include?(record.id) }
    rows.each_with_index do |row, position|
      attrs = row.slice(*fields.map(&:to_s)).transform_values { |v| v.to_s.strip.presence }
      next if attrs.values.all?(&:nil?) && row["id"].blank?
      record = row["id"].present? ? association.detect { |r| r.id == row["id"].to_i } : association.build
      next unless record
      record.assign_attributes(attrs.merge("position" => position))
      record.value = 0 if record.respond_to?(:value) && record.value.nil?
      if row.key?("achieved") && record.respond_to?(:achieved_at)
        record.achieved_at = row["achieved"] == "1" ? (record.achieved_at || Time.current) : nil
      end
    end
  end

  def sync_photo_rows(rows)
    rows = normalize_rows(rows)
    kept_ids = rows.filter_map { |r| r["id"].presence&.to_i }
    photos.each { |photo| photo.mark_for_destruction unless kept_ids.include?(photo.id) }
    rows.each_with_index do |row, position|
      if row["id"].present?
        photo = photos.detect { |p| p.id == row["id"].to_i }
        photo&.assign_attributes(caption: row["caption"].to_s.strip.presence, position: position)
      elsif row["image"].present?
        photos.build(caption: row["caption"].to_s.strip.presence, position: position, image: row["image"])
      end
    end
  end

  # Les lignes arrivent indexées (`rows[n17][title]`) : on garde l'ordre du
  # formulaire.
  def normalize_rows(rows)
    rows = rows.to_unsafe_h if rows.respond_to?(:to_unsafe_h)
    rows = rows.values if rows.is_a?(Hash)
    Array(rows).map { |r| (r.respond_to?(:to_unsafe_h) ? r.to_unsafe_h : r.to_h).stringify_keys }
  end

  def project_of_the_hub
    return unless project && hub
    errors.add(:project_id, :invalid) unless project.hub_id == hub_id
  end

  def dates_in_order
    return unless starts_on && ends_on
    errors.add(:ends_on, :before_start) if ends_on < starts_on
  end

  def referent_of_the_hub
    return unless referent && hub
    errors.add(:referent_id, :invalid) unless self.class.hub_ids_for(referent).include?(hub_id)
  end
end
